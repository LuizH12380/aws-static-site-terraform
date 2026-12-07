"""Testes do scripts/pr_report.py (comentário-resumo do workflow de PR)."""

import json

import pytest

import pr_report

RUN_URL = "https://github.com/exemplo/site/actions/runs/123"


def _checkov_result(check_type="terraform", failed=(), skipped=(), passed=3):
    return {
        "check_type": check_type,
        "results": {
            "passed_checks": [{"check_id": f"CKV_OK_{i}"} for i in range(passed)],
            "failed_checks": list(failed),
            "skipped_checks": list(skipped),
            "parsing_errors": [],
        },
        "summary": {
            "passed": passed,
            "failed": len(failed),
            "skipped": len(skipped),
            "parsing_errors": 0,
            "checkov_version": "3.4.14",
        },
    }


FALHA_S3 = {
    "check_id": "CKV_AWS_18",
    "check_name": "Ensure the S3 bucket has access logging enabled",
    "resource": "module.static_site.aws_s3_bucket.this",
    "file_path": "/modules/static-site/main.tf",
    "file_line_range": [15, 19],
    "guideline": "https://docs.example.com/ckv-aws-18",
}

SUPRIMIDO_WAF = {
    "check_id": "CKV_AWS_68",
    "check_name": "CloudFront Distribution should have WAF enabled",
    "resource": "aws_cloudfront_distribution.this",
    "file_path": "/modules/static-site/cdn.tf",
    "file_line_range": [61, 130],
    "check_result": {"result": "SKIPPED", "suppress_comment": "WAF custa ~US$ 5/mês; ver ADR 0004"},
}

SUPRIMIDO_SEM_MOTIVO = {
    "check_id": "CKV_AWS_374",
    "check_name": "Ensure geo restriction is enabled",
    "resource": "aws_cloudfront_distribution.this",
    "file_path": "/modules/static-site/cdn.tf",
    "file_line_range": [61, 130],
    "check_result": {"result": "SKIPPED", "suppress_comment": "No comment provided"},
}


# --- parse_check -------------------------------------------------------------


def test_parse_check_separa_nome_e_resultado():
    assert pr_report.parse_check("terraform fmt=success") == ("terraform fmt", "success")


def test_parse_check_resultado_vazio_vira_skipped():
    # Passo que não rodou (ex.: job cancelado) chega como string vazia.
    assert pr_report.parse_check("tflint=") == ("tflint", "skipped")


@pytest.mark.parametrize("valor", ["sem-igual", "=success", "fmt=talvez"])
def test_parse_check_rejeita_formato_invalido(valor):
    with pytest.raises(ValueError):
        pr_report.parse_check(valor)


# --- load_checkov ------------------------------------------------------------


def test_load_checkov_arquivo_ausente_devolve_none(tmp_path):
    assert pr_report.load_checkov(tmp_path / "nao-existe.json") is None


def test_load_checkov_soma_varios_frameworks(tmp_path):
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(
        json.dumps(
            [
                _checkov_result("terraform", failed=[FALHA_S3], skipped=[SUPRIMIDO_WAF]),
                _checkov_result("github_actions", passed=10),
            ]
        ),
        encoding="utf-8",
    )

    resumo = pr_report.load_checkov(arquivo)

    assert (resumo.passed, resumo.failed, resumo.skipped) == (13, 1, 1)
    assert resumo.version == "3.4.14"
    assert resumo.failures[0].check_id == "CKV_AWS_18"
    assert resumo.failures[0].location == "modules/static-site/main.tf:15-19"
    assert resumo.suppressions[0].reason == "WAF custa ~US$ 5/mês; ver ADR 0004"


def test_load_checkov_aceita_objeto_unico(tmp_path):
    # Com um só framework o Checkov grava um objeto, não uma lista.
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(json.dumps(_checkov_result(passed=2)), encoding="utf-8")

    resumo = pr_report.load_checkov(arquivo)

    assert (resumo.passed, resumo.failed, resumo.skipped) == (2, 0, 0)


def test_load_checkov_aceita_resultado_vazio(tmp_path):
    # Sem nada para varrer, o Checkov grava só o resumo zerado.
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(
        json.dumps({"passed": 0, "failed": 0, "skipped": 0, "parsing_errors": 0}),
        encoding="utf-8",
    )

    resumo = pr_report.load_checkov(arquivo)

    assert (resumo.passed, resumo.failed, resumo.skipped) == (0, 0, 0)


def test_load_checkov_usa_contagens_do_summary(tmp_path):
    # Com --quiet o Checkov omite passed/skipped da lista, mas o summary é completo.
    relatorio = _checkov_result(passed=0)
    relatorio["summary"].update(passed=32, skipped=9)
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(json.dumps([relatorio]), encoding="utf-8")

    resumo = pr_report.load_checkov(arquivo)

    assert (resumo.passed, resumo.failed, resumo.skipped) == (32, 0, 9)


def test_supressao_sem_motivo_e_detectada(tmp_path):
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(
        json.dumps(_checkov_result(skipped=[SUPRIMIDO_WAF, SUPRIMIDO_SEM_MOTIVO])),
        encoding="utf-8",
    )

    resumo = pr_report.load_checkov(arquivo)

    justificadas = {s.check_id: s.justified for s in resumo.suppressions}
    assert justificadas == {"CKV_AWS_68": True, "CKV_AWS_374": False}


# --- render ------------------------------------------------------------------


def _resumo(tmp_path, **kwargs):
    arquivo = tmp_path / "results_json.json"
    arquivo.write_text(json.dumps(_checkov_result(**kwargs)), encoding="utf-8")
    return pr_report.load_checkov(arquivo)


def test_render_comeca_com_marcador_para_edicao():
    corpo = pr_report.render([("terraform fmt", "success")], None, RUN_URL, "abc1234def")
    assert corpo.startswith(pr_report.MARKER + "\n")


def test_render_tudo_verde(tmp_path):
    checks = [("terraform fmt", "success"), ("checkov", "success")]
    corpo = pr_report.render(checks, _resumo(tmp_path), RUN_URL, "abc1234def")

    assert "Todos os checks passaram" in corpo
    assert "| terraform fmt | ✅ success |" in corpo
    assert "**3** aprovados, **0** falhos, **0** suprimidos" in corpo
    assert "Checkov 3.4.14" in corpo
    assert RUN_URL in corpo
    assert "`abc1234`" in corpo


def test_render_com_falha_lista_achados(tmp_path):
    checks = [("terraform fmt", "failure"), ("checkov", "failure")]
    corpo = pr_report.render(checks, _resumo(tmp_path, failed=[FALHA_S3]), RUN_URL, "abc1234")

    assert "2 check(s) falharam" in corpo
    assert "| terraform fmt | ❌ failure |" in corpo
    assert "`CKV_AWS_18`" in corpo
    assert "`module.static_site.aws_s3_bucket.this`" in corpo
    assert "`modules/static-site/main.tf:15-19`" in corpo


def test_render_mostra_supressoes_com_motivo(tmp_path):
    resumo = _resumo(tmp_path, skipped=[SUPRIMIDO_WAF, SUPRIMIDO_SEM_MOTIVO])
    corpo = pr_report.render([("checkov", "success")], resumo, RUN_URL, "abc1234")

    assert "<details>" in corpo
    assert "WAF custa ~US$ 5/mês; ver ADR 0004" in corpo
    assert "⚠️ sem justificativa" in corpo


def test_render_sem_resultado_do_checkov():
    corpo = pr_report.render([("checkov", "failure")], None, RUN_URL, "abc1234")
    assert "Resultado do Checkov indisponível" in corpo


def test_render_escapa_barra_vertical_nas_celulas(tmp_path):
    falha = {**FALHA_S3, "check_name": "a | b"}
    corpo = pr_report.render([("checkov", "failure")], _resumo(tmp_path, failed=[falha]), "", "x")
    assert "a \\| b" in corpo


def test_render_limita_quantidade_de_achados(tmp_path):
    falhas = [{**FALHA_S3, "check_id": f"CKV_AWS_{i}"} for i in range(30)]
    corpo = pr_report.render([("checkov", "failure")], _resumo(tmp_path, failed=falhas), "", "x")

    assert "`CKV_AWS_24`" in corpo
    assert "`CKV_AWS_25`" not in corpo
    assert "e mais 5 achado(s)" in corpo


# --- main --------------------------------------------------------------------


def test_main_grava_arquivo(tmp_path):
    checkov = tmp_path / "results_json.json"
    checkov.write_text(json.dumps(_checkov_result()), encoding="utf-8")
    saida = tmp_path / "comentario.md"

    codigo = pr_report.main(
        [
            "--check",
            "terraform fmt=success",
            "--check",
            "terraform test=failure",
            "--checkov-json",
            str(checkov),
            "--run-url",
            RUN_URL,
            "--sha",
            "abc1234",
            "--output",
            str(saida),
        ]
    )

    assert codigo == 0
    texto = saida.read_text(encoding="utf-8")
    assert texto.startswith(pr_report.MARKER)
    assert "| terraform test | ❌ failure |" in texto


def test_main_check_invalido_retorna_erro(capsys):
    assert pr_report.main(["--check", "fmt"]) == 2
    assert "formato" in capsys.readouterr().err
