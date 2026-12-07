from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


@pytest.fixture
def site_dir(tmp_path: Path) -> Path:
    """Pasta de site mínima e controlada para os testes."""
    (tmp_path / "index.html").write_text("<!doctype html><title>Oi</title>", encoding="utf-8")
    (tmp_path / "404.html").write_text("<!doctype html><title>404</title>", encoding="utf-8")
    (tmp_path / "assets").mkdir()
    (tmp_path / "assets" / "styles.css").write_text("body{margin:0}", encoding="utf-8")
    (tmp_path / "assets" / "app.js").write_text("console.log(1)", encoding="utf-8")
    (tmp_path / "assets" / "logo.svg").write_text("<svg/>", encoding="utf-8")
    (tmp_path / ".DS_Store").write_bytes(b"lixo")
    return tmp_path
