"""Teste de integração ponta a ponta da parte S3 contra a LocalStack 4.9.

1. `terraform apply` do examples/basic com use_localstack=true (cria bucket + IAM);
   e o bucket de logs de acesso;
2. `scripts/deploy.py` envia a pasta site/;
3. confere objetos, Content-Type, Cache-Control e configurações do bucket;
4. `terraform destroy` no final.

Rode com a LocalStack no ar:
    docker run -d --name localstack -p 127.0.0.1:4566:4566 localstack/localstack:4.9
    LOCALSTACK_ENDPOINT=http://localhost:4566 uv run pytest -m integration
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import urllib.request
import uuid
from pathlib import Path

import boto3
import pytest

import deploy

pytestmark = pytest.mark.integration

ROOT = Path(__file__).resolve().parents[2]
ENDPOINT = os.environ.get("LOCALSTACK_ENDPOINT", "http://localhost:4566")
REGION = "us-east-1"


def _localstack_no_ar() -> bool:
    try:
        with urllib.request.urlopen(f"{ENDPOINT}/_localstack/health", timeout=3) as resp:  # noqa: S310
            return resp.status == 200
    except OSError:
        return False


def _terraform(workdir: Path, *args: str) -> str:
    proc = subprocess.run(
        ["terraform", *args],
        cwd=workdir,
        capture_output=True,
        text=True,
        check=False,
        env={**os.environ, "TF_IN_AUTOMATION": "1"},
    )
    if proc.returncode != 0:
        pytest.fail(f"terraform {' '.join(args)} falhou:\n{proc.stdout}\n{proc.stderr}")
    return proc.stdout


@pytest.fixture(scope="module", autouse=True)
def _ambiente_localstack():
    if not _localstack_no_ar():
        pytest.fail(f"LocalStack não respondeu em {ENDPOINT} (defina LOCALSTACK_ENDPOINT).")
    if shutil.which("terraform") is None:
        pytest.fail("terraform não encontrado no PATH.")
    mp = pytest.MonkeyPatch()
    mp.setenv("AWS_ACCESS_KEY_ID", "test")
    mp.setenv("AWS_SECRET_ACCESS_KEY", "test")
    mp.setenv("AWS_DEFAULT_REGION", REGION)
    mp.setenv("AWS_ENDPOINT_URL", ENDPOINT)
    mp.delenv("AWS_PROFILE", raising=False)
    yield
    mp.undo()


@pytest.fixture(scope="module")
def infra(tmp_path_factory):
    """Aplica examples/basic numa cópia isolada (o estado não suja o repositório)."""
    work = tmp_path_factory.mktemp("tf")
    ignore = shutil.ignore_patterns(".terraform", "*.tfstate*", "terraform.tfvars")
    shutil.copytree(ROOT / "modules", work / "modules", ignore=ignore)
    shutil.copytree(ROOT / "examples" / "basic", work / "examples" / "basic", ignore=ignore)
    example = work / "examples" / "basic"

    bucket = f"it-site-{uuid.uuid4().hex[:10]}"
    tf_vars = [
        "-var=use_localstack=true",
        f"-var=localstack_endpoint={ENDPOINT}",
        f"-var=bucket_name={bucket}",
        "-var=github_repository=exemplo/site",
    ]
    _terraform(example, "init", "-input=false", "-no-color")
    _terraform(example, "apply", "-auto-approve", "-input=false", "-no-color", *tf_vars)
    outputs = {k: v["value"] for k, v in json.loads(_terraform(example, "output", "-json")).items()}
    try:
        yield outputs
    finally:
        _terraform(example, "destroy", "-auto-approve", "-input=false", "-no-color", *tf_vars)


@pytest.fixture(scope="module")
def s3():
    return boto3.client("s3", endpoint_url=ENDPOINT, region_name=REGION)


@pytest.fixture(scope="module")
def publicado(infra):
    """Roda o script de deploy de verdade, como no GitHub Actions."""
    codigo = deploy.main(["--site-dir", str(ROOT / "site"), "--bucket", infra["bucket_name"]])
    assert codigo == 0
    return infra["bucket_name"]


def test_terraform_cria_bucket_sem_cdn(infra, s3):
    # Saídas nulas (CDN desligada) não aparecem em `terraform output -json`.
    assert infra.get("distribution_id") is None
    s3.head_bucket(Bucket=infra["bucket_name"])


def test_bucket_e_privado_e_criptografado(infra, s3):
    bucket = infra["bucket_name"]

    bloqueio = s3.get_public_access_block(Bucket=bucket)["PublicAccessBlockConfiguration"]
    assert all(bloqueio.values())

    regras = s3.get_bucket_encryption(Bucket=bucket)["ServerSideEncryptionConfiguration"]["Rules"]
    assert regras[0]["ApplyServerSideEncryptionByDefault"]["SSEAlgorithm"] == "AES256"

    assert s3.get_bucket_versioning(Bucket=bucket)["Status"] == "Enabled"

    politica = json.loads(s3.get_bucket_policy(Bucket=bucket)["Policy"])
    efeitos = {stmt["Effect"] for stmt in politica["Statement"]}
    assert efeitos == {"Deny"}


def test_bucket_expira_versoes_antigas(infra, s3):
    regras = s3.get_bucket_lifecycle_configuration(Bucket=infra["bucket_name"])["Rules"]
    assert len(regras) == 1
    assert regras[0]["Status"] == "Enabled"
    assert regras[0]["NoncurrentVersionExpiration"]["NoncurrentDays"] == 30
    assert regras[0]["AbortIncompleteMultipartUpload"]["DaysAfterInitiation"] == 7


def test_bucket_de_origem_envia_logs_ao_bucket_de_logs(infra, s3):
    logs = infra["access_logs_bucket_name"]
    assert logs == f"{infra['bucket_name']}-logs"

    destino = s3.get_bucket_logging(Bucket=infra["bucket_name"])["LoggingEnabled"]
    assert destino == {"TargetBucket": logs, "TargetPrefix": "s3/"}


def test_bucket_de_logs_privado_e_com_retencao(infra, s3):
    logs = infra["access_logs_bucket_name"]

    bloqueio = s3.get_public_access_block(Bucket=logs)["PublicAccessBlockConfiguration"]
    assert all(bloqueio.values())

    regras = s3.get_bucket_encryption(Bucket=logs)["ServerSideEncryptionConfiguration"]["Rules"]
    assert regras[0]["ApplyServerSideEncryptionByDefault"]["SSEAlgorithm"] == "AES256"

    ciclo = s3.get_bucket_lifecycle_configuration(Bucket=logs)["Rules"]
    assert ciclo[0]["Status"] == "Enabled"
    assert ciclo[0]["Expiration"]["Days"] == 90

    politica = json.loads(s3.get_bucket_policy(Bucket=logs)["Policy"])
    principais = {
        stmt["Principal"]["Service"] for stmt in politica["Statement"] if stmt["Effect"] == "Allow"
    }
    assert principais == {"logging.s3.amazonaws.com"}


def test_bucket_de_logs_aceita_entrega_do_cloudfront(infra, s3):
    concessoes = s3.get_bucket_acl(Bucket=infra["access_logs_bucket_name"])["Grants"]
    ids = {g["Grantee"].get("ID") for g in concessoes if g["Permission"] == "FULL_CONTROL"}
    assert "c4c1ede66af53448b93c283ce9448c4ba468c9432aa01d700d3878632f77d2d0" in ids


def test_bucket_tem_tags_padrao(infra, s3):
    tags = {
        t["Key"]: t["Value"] for t in s3.get_bucket_tagging(Bucket=infra["bucket_name"])["TagSet"]
    }
    assert tags["managed-by"] == "terraform"
    assert tags["project"] == "static-site"
    assert tags["env"] == "dev"


def test_role_de_deploy_restrita_ao_repositorio(infra):
    iam = boto3.client("iam", endpoint_url=ENDPOINT, region_name=REGION)
    nome = infra["deploy_role_arn"].split("/")[-1]
    trust = iam.get_role(RoleName=nome)["Role"]["AssumeRolePolicyDocument"]
    if isinstance(trust, str):
        trust = json.loads(trust)
    condicao = trust["Statement"][0]["Condition"]["StringEquals"]
    assert (
        condicao["token.actions.githubusercontent.com:sub"]
        == "repo:exemplo/site:ref:refs/heads/main"
    )


def test_deploy_envia_todos_os_arquivos(publicado, s3):
    remotos = {o["Key"] for o in s3.list_objects_v2(Bucket=publicado)["Contents"]}
    assert remotos == set(deploy.collect_files(ROOT / "site"))


@pytest.mark.parametrize(
    ("chave", "content_type", "cache"),
    [
        ("index.html", "text/html; charset=utf-8", "no-cache"),
        ("404.html", "text/html; charset=utf-8", "no-cache"),
        ("assets/styles.css", "text/css; charset=utf-8", "public, max-age=31536000, immutable"),
        ("assets/favicon.svg", "image/svg+xml", "public, max-age=31536000, immutable"),
    ],
)
def test_objetos_tem_content_type_e_cache(publicado, s3, chave, content_type, cache):
    meta = s3.head_object(Bucket=publicado, Key=chave)
    assert meta["ContentType"] == content_type
    assert meta["CacheControl"] == cache


def test_conteudo_publicado_e_o_mesmo_do_repositorio(publicado, s3):
    corpo = s3.get_object(Bucket=publicado, Key="index.html")["Body"].read()
    assert corpo == (ROOT / "site" / "index.html").read_bytes()


def test_segundo_deploy_nao_reenvia_e_remove_orfaos(publicado, s3):
    s3.put_object(Bucket=publicado, Key="antigo.html", Body=b"velho")

    resultado = deploy.sync(s3, publicado, ROOT / "site")

    assert resultado.uploaded == []
    assert resultado.deleted == ["antigo.html"]
    remotos = {o["Key"] for o in s3.list_objects_v2(Bucket=publicado)["Contents"]}
    assert "antigo.html" not in remotos
