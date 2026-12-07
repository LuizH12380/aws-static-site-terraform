"""Deploy do site estático: sincroniza uma pasta com o bucket S3 e invalida o CloudFront.

Uso:
    uv run python scripts/deploy.py --site-dir site --bucket NOME [--distribution-id ID]

O bucket e a distribuição também podem vir das variáveis de ambiente SITE_BUCKET e
CLOUDFRONT_DISTRIBUTION_ID. Para a LocalStack, defina AWS_ENDPOINT_URL (suportado
nativamente pelo boto3).
"""

from __future__ import annotations

import argparse
import hashlib
import mimetypes
import os
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

import boto3
from botocore.exceptions import BotoCoreError, ClientError

# Mapa explícito para não depender do /etc/mime.types da máquina.
CONTENT_TYPES = {
    ".html": "text/html",
    ".htm": "text/html",
    ".css": "text/css",
    ".js": "text/javascript",
    ".mjs": "text/javascript",
    ".json": "application/json",
    ".txt": "text/plain",
    ".xml": "application/xml",
    ".webmanifest": "application/manifest+json",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".gif": "image/gif",
    ".webp": "image/webp",
    ".avif": "image/avif",
    ".ico": "image/x-icon",
    ".woff": "font/woff",
    ".woff2": "font/woff2",
    ".pdf": "application/pdf",
}

TEXT_TYPES = {"application/json", "application/xml", "application/manifest+json"}

HTML_CACHE = "no-cache"
ASSET_CACHE = "public, max-age=31536000, immutable"


class DeployError(Exception):
    """Erro esperado de uso/configuração (mensagem amigável, sem traceback)."""


@dataclass
class SyncResult:
    uploaded: list[str] = field(default_factory=list)
    skipped: list[str] = field(default_factory=list)
    deleted: list[str] = field(default_factory=list)


def guess_content_type(key: str) -> str:
    suffix = Path(key).suffix.lower()
    content_type = CONTENT_TYPES.get(suffix) or mimetypes.guess_type(key)[0]
    if content_type is None:
        return "application/octet-stream"
    if content_type.startswith("text/") or content_type in TEXT_TYPES:
        return f"{content_type}; charset=utf-8"
    return content_type


def cache_control_for(key: str) -> str:
    return HTML_CACHE if key.lower().endswith((".html", ".htm")) else ASSET_CACHE


def collect_files(site_dir: Path) -> dict[str, Path]:
    """Mapeia chave S3 -> arquivo local, ignorando arquivos e pastas ocultos."""
    site_dir = Path(site_dir)
    if not site_dir.is_dir():
        raise DeployError(f"a pasta do site não existe: {site_dir}")

    files: dict[str, Path] = {}
    for path in sorted(site_dir.rglob("*")):
        relative = path.relative_to(site_dir)
        if not path.is_file() or any(part.startswith(".") for part in relative.parts):
            continue
        files[relative.as_posix()] = path

    if "index.html" not in files:
        raise DeployError(f"index.html não encontrado em {site_dir}")
    return files


def _md5(path: Path) -> str:
    # MD5 só para comparar com o ETag do S3 (não é uso criptográfico).
    return hashlib.md5(path.read_bytes(), usedforsecurity=False).hexdigest()


def _remote_etags(s3, bucket: str) -> dict[str, str]:
    etags: dict[str, str] = {}
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=bucket):
        for obj in page.get("Contents", []):
            etags[obj["Key"]] = obj["ETag"].strip('"')
    return etags


def sync(
    s3, bucket: str, site_dir: Path, *, delete: bool = True, dry_run: bool = False
) -> SyncResult:
    """Envia arquivos novos/alterados e (opcionalmente) apaga objetos órfãos."""
    local = collect_files(site_dir)
    remote = _remote_etags(s3, bucket)
    result = SyncResult()

    for key, path in local.items():
        if remote.get(key) == _md5(path):
            result.skipped.append(key)
            continue
        result.uploaded.append(key)
        if not dry_run:
            s3.put_object(
                Bucket=bucket,
                Key=key,
                Body=path.read_bytes(),
                ContentType=guess_content_type(key),
                CacheControl=cache_control_for(key),
            )

    if delete:
        result.deleted = sorted(set(remote) - set(local))
        if result.deleted and not dry_run:
            for start in range(0, len(result.deleted), 1000):
                batch = result.deleted[start : start + 1000]
                s3.delete_objects(
                    Bucket=bucket,
                    Delete={"Objects": [{"Key": k} for k in batch], "Quiet": True},
                )

    return result


def invalidate(cloudfront, distribution_id: str, paths: list[str] | None = None) -> str:
    """Cria uma invalidação (padrão: /*) e devolve o ID dela."""
    paths = paths or ["/*"]
    resp = cloudfront.create_invalidation(
        DistributionId=distribution_id,
        InvalidationBatch={
            "Paths": {"Quantity": len(paths), "Items": paths},
            "CallerReference": f"deploy-{time.time_ns()}",
        },
    )
    return resp["Invalidation"]["Id"]


def _parse_args(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--site-dir", default="site", help="pasta com o site (padrão: site)")
    parser.add_argument(
        "--bucket",
        default=os.environ.get("SITE_BUCKET"),
        help="bucket de destino (padrão: $SITE_BUCKET)",
    )
    parser.add_argument(
        "--distribution-id",
        default=os.environ.get("CLOUDFRONT_DISTRIBUTION_ID") or None,
        help="ID da distribuição a invalidar (padrão: $CLOUDFRONT_DISTRIBUTION_ID)",
    )
    parser.add_argument("--no-delete", action="store_true", help="não apaga objetos órfãos")
    parser.add_argument("--dry-run", action="store_true", help="só mostra o que faria")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = _parse_args(argv)
    if not args.bucket:
        print("Erro: informe o bucket com --bucket ou SITE_BUCKET.", file=sys.stderr)
        return 2

    prefix = "[dry-run] " if args.dry_run else ""
    try:
        result = sync(
            boto3.client("s3"),
            args.bucket,
            Path(args.site_dir),
            delete=not args.no_delete,
            dry_run=args.dry_run,
        )
        for key in result.uploaded:
            print(f"{prefix}enviado: {key} ({guess_content_type(key)})")
        for key in result.deleted:
            print(f"{prefix}apagado: {key}")
        print(
            f"{prefix}s3://{args.bucket}: {len(result.uploaded)} enviado(s), "
            f"{len(result.skipped)} sem mudança, {len(result.deleted)} apagado(s)."
        )

        if args.distribution_id and not args.dry_run:
            inval_id = invalidate(boto3.client("cloudfront"), args.distribution_id)
            print(f"Invalidação {inval_id} criada na distribuição {args.distribution_id}.")
        elif not args.distribution_id:
            print("Sem distribuição CloudFront informada: invalidação pulada.")
    except DeployError as exc:
        print(f"Erro: {exc}", file=sys.stderr)
        return 1
    except (ClientError, BotoCoreError) as exc:
        print(f"Erro na AWS: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
