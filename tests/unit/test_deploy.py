"""Testes unitários do scripts/deploy.py com S3 e CloudFront simulados (moto)."""

import boto3
import pytest
from moto import mock_aws

import deploy

BUCKET = "exemplo-site-dev"
REGION = "us-east-1"


@pytest.fixture(autouse=True)
def _credenciais_falsas(monkeypatch):
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "test")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "test")
    monkeypatch.setenv("AWS_DEFAULT_REGION", REGION)
    monkeypatch.delenv("AWS_ENDPOINT_URL", raising=False)
    monkeypatch.delenv("AWS_PROFILE", raising=False)


@pytest.fixture
def s3():
    with mock_aws():
        client = boto3.client("s3", region_name=REGION)
        client.create_bucket(Bucket=BUCKET)
        yield client


def _distribution_id(cloudfront) -> str:
    resp = cloudfront.create_distribution(
        DistributionConfig={
            "CallerReference": "teste",
            "Comment": "teste",
            "Enabled": True,
            "Origins": {
                "Quantity": 1,
                "Items": [
                    {
                        "Id": "s3",
                        "DomainName": f"{BUCKET}.s3.amazonaws.com",
                        "S3OriginConfig": {"OriginAccessIdentity": ""},
                    }
                ],
            },
            "DefaultCacheBehavior": {
                "TargetOriginId": "s3",
                "ViewerProtocolPolicy": "redirect-to-https",
                "MinTTL": 0,
                "ForwardedValues": {"QueryString": False, "Cookies": {"Forward": "none"}},
            },
        }
    )
    return resp["Distribution"]["Id"]


# --- content-type e cache-control ----------------------------------------------------


@pytest.mark.parametrize(
    ("nome", "esperado"),
    [
        ("index.html", "text/html; charset=utf-8"),
        ("assets/styles.css", "text/css; charset=utf-8"),
        ("assets/app.js", "text/javascript; charset=utf-8"),
        ("dados.json", "application/json; charset=utf-8"),
        ("logo.svg", "image/svg+xml"),
        ("foto.png", "image/png"),
        ("foto.webp", "image/webp"),
        ("fonte.woff2", "font/woff2"),
        ("favicon.ico", "image/x-icon"),
        ("sem-extensao", "application/octet-stream"),
    ],
)
def test_content_type(nome, esperado):
    assert deploy.guess_content_type(nome) == esperado


def test_html_nao_fica_em_cache_e_assets_ficam():
    assert deploy.cache_control_for("index.html") == "no-cache"
    assert deploy.cache_control_for("blog/post.html") == "no-cache"
    assert deploy.cache_control_for("assets/styles.css") == "public, max-age=31536000, immutable"


def test_collect_files_ignora_arquivos_ocultos(site_dir):
    arquivos = deploy.collect_files(site_dir)
    assert set(arquivos) == {
        "index.html",
        "404.html",
        "assets/styles.css",
        "assets/app.js",
        "assets/logo.svg",
    }


def test_collect_files_rejeita_pasta_inexistente(tmp_path):
    with pytest.raises(deploy.DeployError, match="não existe"):
        deploy.collect_files(tmp_path / "nada")


def test_collect_files_exige_index(tmp_path):
    (tmp_path / "styles.css").write_text("x", encoding="utf-8")
    with pytest.raises(deploy.DeployError, match="index.html"):
        deploy.collect_files(tmp_path)


# --- sync ---------------------------------------------------------------------------


def test_sync_envia_todos_os_arquivos_com_metadados(s3, site_dir):
    resultado = deploy.sync(s3, BUCKET, site_dir)

    assert sorted(resultado.uploaded) == sorted(deploy.collect_files(site_dir))
    assert resultado.deleted == []

    html = s3.head_object(Bucket=BUCKET, Key="index.html")
    assert html["ContentType"] == "text/html; charset=utf-8"
    assert html["CacheControl"] == "no-cache"

    css = s3.head_object(Bucket=BUCKET, Key="assets/styles.css")
    assert css["ContentType"] == "text/css; charset=utf-8"
    assert css["CacheControl"] == "public, max-age=31536000, immutable"

    corpo = s3.get_object(Bucket=BUCKET, Key="assets/styles.css")["Body"].read()
    assert corpo == b"body{margin:0}"


def test_sync_remove_objetos_orfaos(s3, site_dir):
    s3.put_object(Bucket=BUCKET, Key="antigo.html", Body=b"velho")

    resultado = deploy.sync(s3, BUCKET, site_dir)

    assert resultado.deleted == ["antigo.html"]
    chaves = {o["Key"] for o in s3.list_objects_v2(Bucket=BUCKET)["Contents"]}
    assert "antigo.html" not in chaves


def test_sync_sem_delete_mantem_orfaos(s3, site_dir):
    s3.put_object(Bucket=BUCKET, Key="antigo.html", Body=b"velho")

    resultado = deploy.sync(s3, BUCKET, site_dir, delete=False)

    assert resultado.deleted == []
    s3.head_object(Bucket=BUCKET, Key="antigo.html")


def test_sync_pula_arquivos_iguais(s3, site_dir):
    deploy.sync(s3, BUCKET, site_dir)
    (site_dir / "index.html").write_text("<!doctype html><title>Novo</title>", encoding="utf-8")

    resultado = deploy.sync(s3, BUCKET, site_dir)

    assert resultado.uploaded == ["index.html"]
    assert len(resultado.skipped) == 4


def test_sync_dry_run_nao_altera_o_bucket(s3, site_dir):
    s3.put_object(Bucket=BUCKET, Key="antigo.html", Body=b"velho")

    resultado = deploy.sync(s3, BUCKET, site_dir, dry_run=True)

    assert "index.html" in resultado.uploaded
    assert resultado.deleted == ["antigo.html"]
    chaves = {o["Key"] for o in s3.list_objects_v2(Bucket=BUCKET)["Contents"]}
    assert chaves == {"antigo.html"}


# --- invalidação ----------------------------------------------------------------------


def test_invalidate_cria_invalidacao_de_tudo():
    with mock_aws():
        cloudfront = boto3.client("cloudfront", region_name=REGION)
        dist_id = _distribution_id(cloudfront)

        inval_id = deploy.invalidate(cloudfront, dist_id)

        inval = cloudfront.get_invalidation(DistributionId=dist_id, Id=inval_id)["Invalidation"]
        assert inval["InvalidationBatch"]["Paths"]["Items"] == ["/*"]


# --- CLI ------------------------------------------------------------------------------


def test_main_faz_sync_e_invalida(site_dir, capsys):
    with mock_aws():
        boto3.client("s3", region_name=REGION).create_bucket(Bucket=BUCKET)
        cloudfront = boto3.client("cloudfront", region_name=REGION)
        dist_id = _distribution_id(cloudfront)

        codigo = deploy.main(
            ["--site-dir", str(site_dir), "--bucket", BUCKET, "--distribution-id", dist_id]
        )

        assert codigo == 0
        lista = cloudfront.list_invalidations(DistributionId=dist_id)["InvalidationList"]
        assert lista["Quantity"] == 1
    saida = capsys.readouterr().out
    assert "5 enviado(s)" in saida
    assert "Invalidação" in saida


def test_main_le_bucket_do_ambiente(site_dir, monkeypatch):
    monkeypatch.setenv("SITE_BUCKET", BUCKET)
    with mock_aws():
        s3 = boto3.client("s3", region_name=REGION)
        s3.create_bucket(Bucket=BUCKET)

        assert deploy.main(["--site-dir", str(site_dir)]) == 0
        s3.head_object(Bucket=BUCKET, Key="index.html")


def test_main_sem_bucket_falha_com_mensagem(site_dir, monkeypatch, capsys):
    monkeypatch.delenv("SITE_BUCKET", raising=False)

    assert deploy.main(["--site-dir", str(site_dir)]) == 2
    assert "bucket" in capsys.readouterr().err.lower()


def test_main_bucket_inexistente_falha_sem_traceback(site_dir, capsys):
    with mock_aws():
        codigo = deploy.main(["--site-dir", str(site_dir), "--bucket", "nao-existe"])
    assert codigo == 1
    assert "erro" in capsys.readouterr().err.lower()
