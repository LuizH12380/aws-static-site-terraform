"""Monta o comentário-resumo do workflow de pull request (pr-checks.yml).

Só usa a biblioteca padrão: roda com o python3 do runner, sem `uv sync`.

Exemplo:
    python3 scripts/pr_report.py \\
        --check "terraform fmt=success" --check "checkov=failure" \\
        --checkov-json .checkov-out/results_json.json \\
        --run-url "$RUN_URL" --sha "$GITHUB_SHA" --output pr-comment.md
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path

# Marcador oculto usado pelo workflow para achar e editar o comentário anterior.
MARKER = "<!-- pr-checks:aws-static-site-terraform -->"

OUTCOMES = {"success", "failure", "cancelled", "skipped"}
ICONS = {"success": "✅", "failure": "❌", "cancelled": "⛔", "skipped": "⏭️"}

# Texto que o Checkov usa quando o `checkov:skip=<ID>` não traz motivo.
NO_REASON = {"", "no comment provided"}

MAX_FINDINGS = 25


@dataclass(frozen=True)
class Finding:
    check_id: str
    name: str
    resource: str
    location: str


@dataclass(frozen=True)
class Suppression:
    check_id: str
    resource: str
    reason: str

    @property
    def justified(self) -> bool:
        return self.reason.strip().lower() not in NO_REASON


@dataclass
class CheckovSummary:
    passed: int = 0
    failed: int = 0
    skipped: int = 0
    version: str | None = None
    failures: list[Finding] = field(default_factory=list)
    suppressions: list[Suppression] = field(default_factory=list)


def parse_check(value: str) -> tuple[str, str]:
    """Converte "nome=outcome" (outcome de steps.<id>.outcome) em tupla."""
    name, sep, outcome = value.partition("=")
    name, outcome = name.strip(), outcome.strip().lower() or "skipped"
    if not sep or not name or outcome not in OUTCOMES:
        valid = "|".join(sorted(OUTCOMES))
        raise ValueError(f"formato inválido: {value!r} (use nome={valid})")
    return name, outcome


def _location(check: dict) -> str:
    path = str(check.get("file_path", "?")).lstrip("/")
    lines = check.get("file_line_range") or []
    return f"{path}:{lines[0]}-{lines[1]}" if len(lines) == 2 else path


def load_checkov(path: Path) -> CheckovSummary | None:
    """Lê o results_json.json do Checkov (lista por framework ou objeto único)."""
    if not path.is_file():
        return None
    data = json.loads(path.read_text(encoding="utf-8"))
    reports = data if isinstance(data, list) else [data]

    summary = CheckovSummary()
    for report in reports:
        results = report.get("results")
        if results is None:  # varredura vazia: só o resumo zerado
            continue
        counts = report.get("summary", {})
        summary.version = summary.version or counts.get("checkov_version")
        # O summary é completo mesmo com --quiet (que esvazia as listas).
        summary.passed += counts.get("passed", len(results.get("passed_checks", [])))
        summary.failed += counts.get("failed", len(results.get("failed_checks", [])))
        summary.skipped += counts.get("skipped", len(results.get("skipped_checks", [])))
        for check in results.get("failed_checks", []):
            summary.failures.append(
                Finding(
                    check_id=check.get("check_id", "?"),
                    name=check.get("check_name", ""),
                    resource=check.get("resource", "?"),
                    location=_location(check),
                )
            )
        for check in results.get("skipped_checks", []):
            reason = (check.get("check_result") or {}).get("suppress_comment") or ""
            summary.suppressions.append(
                Suppression(check.get("check_id", "?"), check.get("resource", "?"), reason)
            )
    return summary


def _cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def _render_checkov(checkov: CheckovSummary | None) -> list[str]:
    if checkov is None:
        return ["Resultado do Checkov indisponível (o passo não gerou o JSON; veja o log)."]

    version = f" {checkov.version}" if checkov.version else ""
    lines = [
        f"Checkov{version}: **{checkov.passed}** aprovados, **{checkov.failed}** falhos, "
        f"**{checkov.skipped}** suprimidos.",
    ]
    if checkov.failures:
        lines += ["", "| Regra | Descrição | Recurso | Local |", "|---|---|---|---|"]
        for f in checkov.failures[:MAX_FINDINGS]:
            lines.append(
                f"| `{f.check_id}` | {_cell(f.name)} | `{_cell(f.resource)}` | `{f.location}` |"
            )
        extra = len(checkov.failures) - MAX_FINDINGS
        if extra > 0:
            lines.append(f"\n... e mais {extra} achado(s); veja o log completo.")
    if checkov.suppressions:
        lines += [
            "",
            f"<details><summary>Supressões ({checkov.skipped})</summary>",
            "",
            "| Regra | Recurso | Justificativa |",
            "|---|---|---|",
        ]
        for s in checkov.suppressions:
            reason = _cell(s.reason) if s.justified else "⚠️ sem justificativa"
            lines.append(f"| `{s.check_id}` | `{_cell(s.resource)}` | {reason} |")
        lines += ["", "</details>"]
    return lines


def render(
    checks: list[tuple[str, str]],
    checkov: CheckovSummary | None,
    run_url: str,
    sha: str,
) -> str:
    failed = [name for name, outcome in checks if outcome != "success"]
    headline = (
        "✅ Todos os checks passaram"
        if not failed
        else f"❌ {len(failed)} check(s) falharam: {', '.join(failed)}"
    )
    lines = [
        MARKER,
        "## Checks de Terraform e segurança",
        "",
        f"**{headline}** no commit `{sha[:7]}`.",
        "",
        "| Check | Resultado |",
        "|---|---|",
    ]
    lines += [f"| {_cell(name)} | {ICONS[outcome]} {outcome} |" for name, outcome in checks]
    lines += ["", "### Checkov (IaC)", "", *_render_checkov(checkov), ""]
    footer = "Sem credencial AWS: testes com `mock_provider` (ver ADR 0003)."
    if run_url:
        footer = f"[Log da execução]({run_url}) · {footer}"
    lines.append(f"<sub>{footer}</sub>")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="append", default=[], help='"nome=outcome"')
    parser.add_argument("--checkov-json", type=Path, default=Path("results_json.json"))
    parser.add_argument("--run-url", default="")
    parser.add_argument("--sha", default="")
    parser.add_argument("--output", type=Path, help="arquivo de saída (padrão: stdout)")
    args = parser.parse_args(argv)

    try:
        checks = [parse_check(value) for value in args.check]
    except ValueError as exc:
        print(f"erro: {exc}", file=sys.stderr)
        return 2

    body = render(checks, load_checkov(args.checkov_json), args.run_url, args.sha)
    if args.output:
        args.output.write_text(body, encoding="utf-8")
    else:
        sys.stdout.write(body)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
