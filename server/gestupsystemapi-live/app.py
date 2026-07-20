import os
import base64
import secrets
import psycopg2
import datetime
import uuid
import functools
import hmac
import hashlib
import time
import json
import re
import shutil
import subprocess
import zipfile
import mimetypes
import smtplib
from zoneinfo import ZoneInfo
from email.message import EmailMessage
from io import BytesIO
from decimal import Decimal, InvalidOperation
from pathlib import Path
from urllib.parse import quote_plus
from psycopg2 import sql
from psycopg2.extras import Json, RealDictCursor
from flask import Flask, request, jsonify, render_template, session, redirect, url_for, flash, abort, send_file
from werkzeug.security import generate_password_hash, check_password_hash
from werkzeug.utils import secure_filename
from mercadopago.webhook import (
    InvalidWebhookSignatureError,
    WebhookSignatureValidator,
)
import requests
try:
    from PIL import Image, ImageOps, ImageDraw, ImageFont
except ImportError:
    Image = ImageOps = ImageDraw = ImageFont = None
try:
    import qrcode
except ImportError:
    qrcode = None

template_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), 'templates'))
app = Flask(__name__, template_folder=template_dir)

app.config['SESSION_COOKIE_SECURE'] = True
app.config['SESSION_COOKIE_HTTPONLY'] = True
app.config['SESSION_COOKIE_SAMESITE'] = 'Lax'
app.config['MAX_CONTENT_LENGTH'] = 50 * 1024 * 1024

APP_ENV = str(os.environ.get("FLASK_ENV") or os.environ.get("APP_ENV") or "development").strip().lower()
IS_PRODUCTION = APP_ENV == "production" or bool(os.environ.get("FLY_APP_NAME"))
REQUIRED_PRODUCTION_SECRETS = ("SECRET_KEY", "ADMIN_PASSWORD", "API_SECRET_KEY", "DATABASE_URL", "JWT_SECRET_KEY")
if IS_PRODUCTION:
    missing_secrets = [name for name in REQUIRED_PRODUCTION_SECRETS if not os.environ.get(name)]
    if missing_secrets:
        raise RuntimeError("Configuracao de producao incompleta. Defina: " + ", ".join(missing_secrets))

app.secret_key = os.environ.get('SECRET_KEY') or 'dev-secret-key-change-me'
DATABASE_URL = os.environ.get('DATABASE_URL')
ADMIN_PASSWORD = os.environ.get('ADMIN_PASSWORD') or 'dev-admin-password'
JWT_SECRET_KEY = os.environ.get("JWT_SECRET_KEY") or "dev-jwt-secret-change-me"
JWT_ACCESS_TTL_SECONDS = int(os.environ.get("JWT_ACCESS_TTL_SECONDS", "3600"))
REFRESH_TOKEN_TTL_DAYS = int(os.environ.get("REFRESH_TOKEN_TTL_DAYS", "30"))
PASSWORD_RESET_TTL_MINUTES = int(os.environ.get("PASSWORD_RESET_TTL_MINUTES", "30"))
AUTH_MAX_FAILED_ATTEMPTS = int(os.environ.get("AUTH_MAX_FAILED_ATTEMPTS", "5"))
AUTH_LOCK_MINUTES = int(os.environ.get("AUTH_LOCK_MINUTES", "15"))
DIAS_AVISO_VENCIMENTO = 1
TRIAL_DURATION_DAYS = 15
BUSINESS_TIMEZONE = ZoneInfo(os.environ.get("BUSINESS_TIMEZONE", "America/Sao_Paulo"))
PUBLIC_BASE_URL = os.environ.get("PUBLIC_BASE_URL", "https://gestupsystemapi.fly.dev").rstrip("/")
MERCADO_PAGO_ACCESS_TOKEN = os.environ.get("MERCADO_PAGO_ACCESS_TOKEN", "").strip()
MERCADO_PAGO_WEBHOOK_SECRET = os.environ.get("MERCADO_PAGO_WEBHOOK_SECRET", "").strip()
MERCADO_PAGO_API_BASE = "https://api.mercadopago.com"
SMTP_HOST = os.environ.get("SMTP_HOST", "").strip()
SMTP_PORT = int(os.environ.get("SMTP_PORT", "587"))
SMTP_USERNAME = os.environ.get("SMTP_USERNAME", "").strip()
SMTP_PASSWORD = os.environ.get("SMTP_PASSWORD", "")
SMTP_FROM_EMAIL = os.environ.get("SMTP_FROM_EMAIL", SMTP_USERNAME).strip()
SMTP_USE_TLS = os.environ.get("SMTP_USE_TLS", "true").lower() in ("1", "true", "yes")
CURRENT_CONTRACT_VERSION = "2026-06-12-v3"
REQUIRED_CONTRACT_CONFIRMATIONS = (
    "ferramenta_gestao",
    "responsabilidade_dados_documentos",
    "responsabilidade_acessos",
    "responsabilidade_backups",
    "ciencia_bloqueio_licenca",
    "ciencia_backup_google_opcional",
)
API_SECRET_KEY = (
    os.environ.get('API_SECRET_KEY')
    or 'chave-secreta-para-gestupsystem-14042001DS'
).encode('utf-8')
RESTORE_CONFIRMATION_TEXT = "Eu entendo que a restauracao substituira os dados atuais do servidor pelo conteudo do backup."
ALLOWED_EXTENSIONS = {'pdf', 'png', 'jpg', 'jpeg', 'zip'}
ALLOWED_CATALOG_IMAGE_EXTENSIONS = {'jpg', 'jpeg', 'png', 'webp'}
ANNOUNCEMENT_STATUSES = {"rascunho", "ativo", "pausado", "encerrado"}
ANNOUNCEMENT_TARGET_TYPES = {"todos", "licenca", "documento", "plano", "cidade", "estado", "app_version"}
ANNOUNCEMENT_EVENT_TYPES = {"exibido", "visto", "fechado", "clique_whatsapp", "clique_link", "erro_exibicao"}
ALLOWED_ANNOUNCEMENT_EXTENSIONS = {"png", "jpg", "jpeg", "gif", "webp", "svg", "css", "js", "zip"}
ANNOUNCEMENT_MAX_UPLOAD_BYTES = int(os.environ.get("ANNOUNCEMENT_MAX_UPLOAD_BYTES", 15 * 1024 * 1024))
CATALOG_PUBLIC_BASE_URL = os.environ.get("CATALOG_PUBLIC_BASE_URL", "https://gestupsystemapi.fly.dev")
CATALOG_MAX_IMAGE_BYTES = 8 * 1024 * 1024
CATALOG_MODULE_DISABLED_MESSAGE = "Modulo catalogo/vitrine desativado."
TRIAL_LEAD_STATUSES = {"novo", "contatado", "interessado", "sem_resposta", "convertido", "descartado"}
_DATABASE_SETUP_DONE = False

APP_ID_TO_PRODUCT = {
    "gestupsystem-prestador": "prestador",
    "gestupsystem-vehicles": "vehicles",
}
PRODUCT_NAMES = {
    "vehicles": "GestUpSystem Veiculos",
    "prestador": "GestUpSystem Prestador",
}
SUBSCRIPTION_STATUSES = {
    "active",
    "trial",
    "expired",
    "canceled",
    "cancel_at_period_end",
    "blocked",
    "pending",
}
USER_PRODUCT_ROLES = {"owner", "admin", "user"}
PRESTADOR_ADMIN_PLANS = ("free", "pro", "premium")
PRESTADOR_ADMIN_STATUSES = (
    "active",
    "trial",
    "pending",
    "blocked",
    "cancel_at_period_end",
    "expired",
    "canceled",
)
PRESTADOR_PLAN_FEATURES = {
    "free": {
        "max_clients": 5,
        "max_orders": 5,
        "cloud_backup": False,
        "pdf_share": True,
        "advanced_reports": False,
        "advanced_attachments": False,
        "csv_export": False,
        "quote_calculator": False,
        "priority_support": False,
    },
    "pro": {
        "max_clients": None,
        "max_orders": None,
        "cloud_backup": True,
        "pdf_share": True,
        "advanced_reports": False,
        "advanced_attachments": False,
        "csv_export": False,
        "quote_calculator": True,
        "priority_support": False,
    },
    "premium": {
        "max_clients": None,
        "max_orders": None,
        "cloud_backup": True,
        "pdf_share": True,
        "advanced_reports": True,
        "advanced_attachments": True,
        "csv_export": True,
        "quote_calculator": True,
        "priority_support": True,
    },
}
MERCADO_PAGO_PLANS = {
    "pro_monthly": {
        "tier": "pro",
        "label": "Pro Mensal",
        "amount": 29.00,
        "frequency": 1,
        "frequency_type": "months",
        "plan_id": os.environ.get(
            "MP_PLAN_PRO_MONTHLY",
            "f912230570a34a1ca4df25811390dfc9",
        ),
    },
    "premium_monthly": {
        "tier": "premium",
        "label": "Premium Mensal",
        "amount": 49.00,
        "frequency": 1,
        "frequency_type": "months",
        "plan_id": os.environ.get(
            "MP_PLAN_PREMIUM_MONTHLY",
            "b871fed25d06450b80835327bf828465",
        ),
    },
    "pro_annual": {
        "tier": "pro",
        "label": "Pro Anual",
        "amount": 299.00,
        "frequency": 12,
        "frequency_type": "months",
        "plan_id": os.environ.get(
            "MP_PLAN_PRO_ANNUAL",
            "9f7e4551a2df484f99fc60142d8a2cb4",
        ),
    },
    "premium_annual": {
        "tier": "premium",
        "label": "Premium Anual",
        "amount": 499.00,
        "frequency": 12,
        "frequency_type": "months",
        "plan_id": os.environ.get(
            "MP_PLAN_PREMIUM_ANNUAL",
            "987716394e064c4497575fb7030c9480",
        ),
    },
}


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc)


def app_id_to_product(app_id):
    return APP_ID_TO_PRODUCT.get(str(app_id or "").strip().lower())


def client_ip_address():
    return request.headers.get("Fly-Client-IP") or request.headers.get("X-Forwarded-For", "").split(",")[0].strip() or request.remote_addr


def token_hash(token):
    return hashlib.sha256(str(token or "").encode("utf-8")).hexdigest()


def _b64url_encode(value):
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def _b64url_decode(value):
    padding = "=" * (-len(value) % 4)
    return base64.urlsafe_b64decode((value + padding).encode("ascii"))


def create_access_token(usuario_id, product_key):
    now = int(utc_now().timestamp())
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {
        "sub": str(usuario_id),
        "product_key": product_key,
        "type": "access",
        "iat": now,
        "exp": now + JWT_ACCESS_TTL_SECONDS,
        "jti": uuid.uuid4().hex,
    }
    header_part = _b64url_encode(json.dumps(header, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    payload_part = _b64url_encode(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    signing_input = f"{header_part}.{payload_part}".encode("ascii")
    signature = hmac.new(JWT_SECRET_KEY.encode("utf-8"), signing_input, hashlib.sha256).digest()
    return f"{header_part}.{payload_part}.{_b64url_encode(signature)}"


def decode_access_token(token):
    try:
        header_part, payload_part, signature_part = str(token or "").split(".")
        signing_input = f"{header_part}.{payload_part}".encode("ascii")
        expected = hmac.new(JWT_SECRET_KEY.encode("utf-8"), signing_input, hashlib.sha256).digest()
        received = _b64url_decode(signature_part)
        if not hmac.compare_digest(expected, received):
            raise ValueError("assinatura_invalida")
        header = json.loads(_b64url_decode(header_part).decode("utf-8"))
        payload = json.loads(_b64url_decode(payload_part).decode("utf-8"))
        if header.get("alg") != "HS256" or payload.get("type") != "access":
            raise ValueError("token_invalido")
        if int(payload.get("exp") or 0) <= int(utc_now().timestamp()):
            raise ValueError("token_expirado")
        return payload
    except (ValueError, TypeError, json.JSONDecodeError, UnicodeDecodeError):
        return None


def create_refresh_token():
    return secrets.token_urlsafe(48)


def create_password_reset_token():
    return secrets.token_urlsafe(40)


def bearer_token_from_request():
    header = str(request.headers.get("Authorization") or "")
    if not header.lower().startswith("bearer "):
        return ""
    return header.split(" ", 1)[1].strip()


def require_access_token(required_product=None):
    def decorator(view):
        @functools.wraps(view)
        def wrapped(*args, **kwargs):
            token = bearer_token_from_request()
            if not token:
                return jsonify({"ok": False, "error": "access_token_required", "message": "Access token obrigatorio."}), 401
            claims = decode_access_token(token)
            if not claims:
                return jsonify({"ok": False, "error": "invalid_access_token", "message": "Access token invalido ou expirado."}), 401

            app_id = request.headers.get("X-App-Id")
            product_key = app_id_to_product(app_id)
            if not product_key:
                return jsonify({"ok": False, "error": "invalid_app_id", "message": "X-App-Id invalido."}), 400
            if claims.get("product_key") != product_key:
                return jsonify({"ok": False, "error": "product_mismatch", "message": "Token nao pertence a este produto."}), 403
            if required_product and product_key != required_product:
                return jsonify({"ok": False, "error": "product_not_allowed", "message": "Produto nao autorizado para esta rota."}), 403

            request.auth_user_id = int(claims["sub"])
            request.auth_product_key = product_key
            request.auth_claims = claims
            return view(*args, **kwargs)
        return wrapped
    return decorator


def plan_features(product_key, plan):
    if product_key == "prestador":
        return dict(PRESTADOR_PLAN_FEATURES.get(str(plan or "free").lower(), PRESTADOR_PLAN_FEATURES["free"]))
    return {}


def normalize_prestador_admin_plan(value):
    plan = str(value or "").strip().lower()
    return plan if plan in PRESTADOR_ADMIN_PLANS else None


def normalize_prestador_admin_status(value):
    status = str(value or "").strip().lower()
    return status if status in PRESTADOR_ADMIN_STATUSES else None


def disabled_catalog_api_response():
    return jsonify({
        "ok": False,
        "disabled": True,
        "message": CATALOG_MODULE_DISABLED_MESSAGE,
    }), 410


def disabled_catalog_page_response():
    return "Catalogo indisponivel.", 410


def normalize_trial_lead_status(status):
    status = str(status or "novo").strip().lower()
    return status if status in TRIAL_LEAD_STATUSES else "novo"

@app.template_filter('status_formatado')
def status_formatado_filter(licenca):
    """Returns a dictionary with CSS class and text for the status"""
    hoje = business_today()
    
    if licenca['status'] == 'INATIVA':
        return {'css': 'secondary', 'texto': 'INATIVA', 'dias': None}
        
    if licenca['plano'] == 'VITALICIO':
        return {'css': 'success', 'texto': 'VITALÍCIO', 'dias': 9999}
        
    if not licenca['data_expiracao']:
        return {'css': 'danger', 'texto': 'DATA INVÁLIDA', 'dias': 0}
        
    dias = (licenca['data_expiracao'] - hoje).days
    
    if dias < 0:
        return {'css': 'danger', 'texto': 'EXPIRADA', 'dias': dias}
    elif dias <= 5: 
        return {'css': 'warning text-dark', 'texto': f'VENCE EM {dias} DIAS', 'dias': dias}
    else:
        return {'css': 'success', 'texto': 'ATIVA', 'dias': dias}


def require_hmac_signature(f):
    @functools.wraps(f)
    def decorated_function(*args, **kwargs):
        timestamp_str = request.headers.get('X-Request-Timestamp')
        signature_rec = request.headers.get('X-Signature')
        payload_body = request.get_data()
        
        if not timestamp_str or not signature_rec:
            app.logger.warning("Segurança: Requisição rejeitada (Sem cabeçalhos/Cliente Antigo).")
            abort(403)
        try:
            timestamp_int = int(timestamp_str)
            if (int(time.time()) - timestamp_int) > 60:
                app.logger.warning("Segurança: Requisição rejeitada (Timestamp expirado).")
                abort(403)
        except ValueError:
            app.logger.warning("Segurança: Requisição rejeitada (Timestamp inválido).")
            abort(403)

        mensagem = f"{timestamp_str}.".encode('utf-8') + payload_body
        assinatura_calc = hmac.new(API_SECRET_KEY, mensagem, hashlib.sha256).hexdigest()

        if not hmac.compare_digest(assinatura_calc, signature_rec):
            app.logger.warning(f"Segurança: Requisição rejeitada (Assinatura incorreta).")
            abort(403)
            
        return f(*args, **kwargs)
    
    return decorated_function

@app.context_processor
def inject_modules():
    notificacoes_nao_lidas = []
    if 'logged_in' in session:
        verificar_expiracoes_e_notificar()
        conn = get_db_connection()
        if conn:
            try:
                with conn.cursor(cursor_factory=RealDictCursor) as cursor:
                    cursor.execute("""
                        SELECT * FROM tabela_notificacoes 
                        WHERE lida = FALSE AND cliente_id IS NOT NULL
                        ORDER BY data_criacao DESC
                    """)
                    notificacoes_nao_lidas = cursor.fetchall()
            except Exception as e:
                print(f"Erro ao buscar notificações globais: {e}")
            finally:
                conn.close()

    return {
        'modules': {
            'datetime': datetime,
            'DIAS_AVISO_VENCIMENTO': DIAS_AVISO_VENCIMENTO
        },
        'global_notificacoes': notificacoes_nao_lidas,
        'admin_product_names': PRODUCT_NAMES,
        'current_admin_product': session.get('current_product', 'vehicles'),
    }

def get_db_connection():
    try:
        conn = psycopg2.connect(DATABASE_URL)
        return conn
    except Exception as e:
        print(f"ERRO CRÍTICO: Não foi possível conectar ao banco de dados: {e}")
        return None


def get_data_dir():
    configured = Path(os.environ.get("DATA_DIR", "/data"))
    if str(configured) != "/data" or configured.exists():
        try:
            configured.mkdir(parents=True, exist_ok=True)
            return configured
        except OSError:
            pass

    fallback = Path(__file__).resolve().parent / "data"
    fallback.mkdir(parents=True, exist_ok=True)
    return fallback


def ensure_storage_dirs():
    data_dir = get_data_dir()
    for relative_path in [
        "contracts",
        "contracts/pdf",
        "contracts/signatures",
        "catalogos",
        "catalogos/logos",
        "catalogos/fotos",
        "catalogos/thumbs",
        "catalogos/share_cards",
        "anuncios",
        "backups",
        "tmp",
        "uploads",
    ]:
        (data_dir / relative_path).mkdir(parents=True, exist_ok=True)
    return data_dir


def safe_filename(value, fallback_prefix="arquivo"):
    filename = secure_filename(str(value or ""))
    if filename:
        return filename
    return f"{fallback_prefix}_{uuid.uuid4().hex}"


def allowed_file(filename, allowed_extensions=None):
    allowed_extensions = allowed_extensions or ALLOWED_EXTENSIONS
    if not filename or "." not in filename:
        return False
    extension = filename.rsplit(".", 1)[1].lower()
    return extension in allowed_extensions


def save_uploaded_file(file_storage, target_dir, filename):
    target = Path(target_dir)
    target.mkdir(parents=True, exist_ok=True)
    destination = target / safe_filename(filename)
    file_storage.save(destination)
    return destination


def get_anuncios_dir():
    anuncios_dir = ensure_storage_dirs() / "anuncios"
    anuncios_dir.mkdir(parents=True, exist_ok=True)
    return anuncios_dir


def get_anuncio_dir(anuncio_id):
    anuncio_dir = get_anuncios_dir() / f"anuncio_{int(anuncio_id)}"
    (anuncio_dir / "assets").mkdir(parents=True, exist_ok=True)
    (anuncio_dir / "html").mkdir(parents=True, exist_ok=True)
    return anuncio_dir


def get_anuncio_assets_dir(anuncio_id):
    assets_dir = get_anuncio_dir(anuncio_id) / "assets"
    assets_dir.mkdir(parents=True, exist_ok=True)
    return assets_dir


def get_anuncio_html_dir(anuncio_id):
    html_dir = get_anuncio_dir(anuncio_id) / "html"
    html_dir.mkdir(parents=True, exist_ok=True)
    return html_dir


def normalize_choice(value, allowed_values, default_value):
    normalized = str(value or default_value).strip().lower()
    return normalized if normalized in allowed_values else default_value


def parse_int_value(value, default_value=0, minimum=None, maximum=None):
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        parsed = default_value
    if minimum is not None:
        parsed = max(minimum, parsed)
    if maximum is not None:
        parsed = min(maximum, parsed)
    return parsed


def parse_bool_value(value, default=False):
    if value is None:
        return default
    return str(value).strip().lower() in {"1", "true", "on", "yes", "sim"}


def announcement_slug_from_title(title, fallback_id=None):
    base = safe_filename(title, "anuncio").lower().replace("_", "-")
    base = re.sub(r"-+", "-", base).strip("-") or "anuncio"
    if fallback_id:
        return f"{base}-{fallback_id}"
    return base


def announcement_base_url():
    configured = os.environ.get("ANNOUNCEMENTS_PUBLIC_BASE_URL") or CATALOG_PUBLIC_BASE_URL
    return configured.rstrip("/")


def validate_announcement_file(file_storage):
    if not file_storage or not file_storage.filename:
        return False, "Arquivo ausente."
    if not allowed_file(file_storage.filename, ALLOWED_ANNOUNCEMENT_EXTENSIONS):
        return False, "Extensao de arquivo nao permitida para anuncios."
    size = getattr(file_storage, "content_length", None)
    if size and size > ANNOUNCEMENT_MAX_UPLOAD_BYTES:
        return False, "Arquivo maior que o limite permitido."
    return True, None


def allowed_zip_member(member_name):
    name = str(member_name or "").replace("\\", "/")
    if not name or name.endswith("/"):
        return False
    if name.startswith("/") or ".." in Path(name).parts:
        return False
    if "." not in Path(name).name:
        return False
    extension = Path(name).suffix.lower().lstrip(".")
    return extension in (ALLOWED_ANNOUNCEMENT_EXTENSIONS - {"zip"})


def register_anuncio_asset(conn, anuncio_id, file_path, original_filename=None, mime_type=None):
    file_path = Path(file_path)
    relative_name = file_path.relative_to(get_anuncio_assets_dir(anuncio_id)).as_posix()
    mime_type = mime_type or mimetypes.guess_type(str(file_path))[0] or "application/octet-stream"
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            """
            INSERT INTO anuncio_assets
                (anuncio_id, filename, original_filename, mime_type, file_path, tamanho_bytes)
            VALUES (%s, %s, %s, %s, %s, %s)
            RETURNING *
            """,
            (
                anuncio_id,
                relative_name,
                original_filename or relative_name,
                mime_type,
                str(file_path),
                file_path.stat().st_size if file_path.exists() else 0,
            ),
        )
        return cursor.fetchone()


def save_anuncio_asset(conn, anuncio_id, file_storage):
    ok, error = validate_announcement_file(file_storage)
    if not ok:
        raise ValueError(error)

    assets_dir = get_anuncio_assets_dir(anuncio_id)
    original_name = file_storage.filename
    extension = original_name.rsplit(".", 1)[1].lower()

    if extension == "zip":
        raw = file_storage.read(ANNOUNCEMENT_MAX_UPLOAD_BYTES + 1)
        if len(raw) > ANNOUNCEMENT_MAX_UPLOAD_BYTES:
            raise ValueError("Arquivo maior que o limite permitido.")
        extracted_assets = []
        with zipfile.ZipFile(BytesIO(raw), "r") as archive:
            for member in archive.infolist():
                if member.file_size > ANNOUNCEMENT_MAX_UPLOAD_BYTES:
                    raise ValueError("ZIP contem arquivo maior que o limite permitido.")
                if member.is_dir():
                    continue
                if not allowed_zip_member(member.filename):
                    raise ValueError("ZIP contem caminho ou extensao insegura.")
                target_path = assets_dir / safe_filename(Path(member.filename).name, "asset")
                if not is_safe_child_path(assets_dir, target_path):
                    raise ValueError("ZIP contem caminho inseguro.")
                with archive.open(member, "r") as source, open(target_path, "wb") as target:
                    shutil.copyfileobj(source, target)
                extracted_assets.append(register_anuncio_asset(conn, anuncio_id, target_path, Path(member.filename).name))
        return extracted_assets

    filename = safe_filename(original_name, "asset")
    destination = assets_dir / filename
    if not is_safe_child_path(assets_dir, destination):
        raise ValueError("Nome de arquivo inseguro.")
    file_storage.save(destination)
    if destination.stat().st_size > ANNOUNCEMENT_MAX_UPLOAD_BYTES:
        destination.unlink(missing_ok=True)
        raise ValueError("Arquivo maior que o limite permitido.")
    return [register_anuncio_asset(conn, anuncio_id, destination, original_name, file_storage.mimetype)]


def clean_old_anuncio_assets(conn, anuncio_id):
    assets_dir = get_anuncio_assets_dir(anuncio_id)
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT id, file_path FROM anuncio_assets WHERE anuncio_id = %s", (anuncio_id,))
        assets = cursor.fetchall()
        for asset in assets:
            file_path = Path(asset["file_path"])
            if not file_path.exists() or not is_safe_child_path(assets_dir, file_path):
                cursor.execute("DELETE FROM anuncio_assets WHERE id = %s", (asset["id"],))


def build_anuncio_public_html(anuncio):
    html_dir = get_anuncio_html_dir(anuncio["id"])
    html_path = html_dir / "index.html"
    html_content = anuncio.get("html_content") if isinstance(anuncio, dict) else anuncio["html_content"]
    html_path.write_text(html_content or "", encoding="utf-8")
    return html_path


def copy_anuncio_files_to_backup(backup_root):
    source = get_anuncios_dir()
    destination = Path(backup_root) / "anuncios"
    if source.exists():
        shutil.copytree(source, destination, dirs_exist_ok=True)
    else:
        destination.mkdir(parents=True, exist_ok=True)
    return calculate_dir_size(destination)


def restore_anuncio_files_from_backup(restore_root):
    source = Path(restore_root) / "anuncios"
    if not source.exists():
        return 0
    destination = get_anuncios_dir()
    destination.mkdir(parents=True, exist_ok=True)
    restored = 0
    for file_path in source.rglob("*"):
        if file_path.is_file():
            relative = file_path.relative_to(source)
            target = destination / relative
            if not is_safe_child_path(destination, target):
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(file_path, target)
            restored += 1
    return restored


def file_sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file_obj:
        for chunk in iter(lambda: file_obj.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def json_default(value):
    if isinstance(value, (datetime.datetime, datetime.date, datetime.time)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, uuid.UUID):
        return str(value)
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return str(value)


def get_client_ip():
    forwarded_for = request.headers.get("X-Forwarded-For", "")
    if forwarded_for:
        return forwarded_for.split(",")[0].strip()
    return request.headers.get("Fly-Client-IP") or request.remote_addr


def normalize_document(value):
    return re.sub(r"\D", "", str(value or ""))


def business_today():
    return datetime.datetime.now(BUSINESS_TIMEZONE).date()


def license_expiration_date(licenca):
    expiration = (licenca or {}).get("data_expiracao")
    if isinstance(expiration, datetime.datetime):
        return expiration.date()
    return expiration


def is_license_expired(licenca, today=None):
    expiration = license_expiration_date(licenca)
    if not expiration:
        return False
    return expiration < (today or business_today())


def license_days_remaining(licenca, today=None):
    expiration = license_expiration_date(licenca)
    if not expiration:
        return 99999
    return (expiration - (today or business_today())).days


def normalize_store_uuid(value, fallback_seed=""):
    text = str(value or "").strip()
    if text:
        try:
            return str(uuid.UUID(text))
        except (ValueError, AttributeError, TypeError):
            pass
    seed = str(fallback_seed or "").strip()
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"gestupsystem:{seed}")) if seed else str(uuid.uuid4())


def normalize_contract_confirmations(value):
    if isinstance(value, str):
        try:
            value = json.loads(value)
        except (TypeError, ValueError, json.JSONDecodeError):
            value = {}
    value = value if isinstance(value, dict) else {}
    return {key: bool(value.get(key)) for key in REQUIRED_CONTRACT_CONFIRMATIONS}


def contract_confirmations_complete(value):
    confirmations = normalize_contract_confirmations(value)
    return all(confirmations.get(key) for key in REQUIRED_CONTRACT_CONFIRMATIONS)


def ensure_store_registration(conn, payload):
    payload = payload or {}
    documento = normalize_document(
        payload.get("documento")
        or payload.get("cpf_cnpj")
        or payload.get("loja_documento")
    )
    hardware_id = str(payload.get("hardware_id") or "").strip()
    fallback_seed = "|".join(
        part for part in (
            hardware_id,
            documento,
            str(payload.get("email") or payload.get("loja_email") or "").strip().lower(),
        )
        if part
    )
    store_uuid = normalize_store_uuid(
        payload.get("store_uuid") or payload.get("loja_uuid"),
        fallback_seed=fallback_seed,
    )
    fly_store_id = parse_int_value(
        payload.get("fly_store_id") or payload.get("server_store_id"),
        default_value=0,
        minimum=0,
    )
    values = {
        "store_uuid": store_uuid,
        "nome_loja": payload.get("nome_loja") or payload.get("loja_nome"),
        "razao_social": payload.get("razao_social"),
        "documento": documento or None,
        "responsavel": payload.get("responsavel") or payload.get("loja_responsavel"),
        "email": payload.get("email") or payload.get("loja_email"),
        "whatsapp": normalize_document(
            payload.get("whatsapp")
            or payload.get("telefone")
            or payload.get("loja_telefone")
        ) or None,
        "endereco": payload.get("endereco") or payload.get("loja_endereco"),
        "cidade": payload.get("cidade"),
        "estado": str(payload.get("estado") or "").strip().upper()[:2] or None,
        "app_version": payload.get("app_version"),
        "hardware_id": hardware_id or None,
        "chave_licenca": payload.get("chave_licenca"),
        "database_mode": payload.get("database_mode") or payload.get("modo"),
    }
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        existing = None
        if fly_store_id:
            cursor.execute(
                "SELECT id, store_uuid FROM lojas_sistema WHERE id = %s LIMIT 1",
                (fly_store_id,),
            )
            existing = cursor.fetchone()
        if existing and str(existing.get("store_uuid")) != store_uuid:
            existing = None
        if existing:
            cursor.execute(
                """
                UPDATE lojas_sistema
                SET nome_loja=COALESCE(%s, nome_loja),
                    razao_social=COALESCE(%s, razao_social),
                    documento=COALESCE(%s, documento),
                    responsavel=COALESCE(%s, responsavel),
                    email=COALESCE(%s, email),
                    whatsapp=COALESCE(%s, whatsapp),
                    endereco=COALESCE(%s, endereco),
                    cidade=COALESCE(%s, cidade),
                    estado=COALESCE(%s, estado),
                    app_version=COALESCE(%s, app_version),
                    hardware_id=COALESCE(%s, hardware_id),
                    chave_licenca=COALESCE(%s, chave_licenca),
                    database_mode=COALESCE(%s, database_mode),
                    atualizado_em=NOW()
                WHERE id=%s
                RETURNING id, store_uuid
                """,
                (
                    values["nome_loja"], values["razao_social"], values["documento"],
                    values["responsavel"], values["email"], values["whatsapp"],
                    values["endereco"], values["cidade"], values["estado"],
                    values["app_version"], values["hardware_id"], values["chave_licenca"],
                    values["database_mode"], existing["id"],
                ),
            )
        else:
            cursor.execute(
                """
                INSERT INTO lojas_sistema (
                    store_uuid, nome_loja, razao_social, documento, responsavel,
                    email, whatsapp, endereco, cidade, estado, app_version,
                    hardware_id, chave_licenca, database_mode
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                ON CONFLICT (store_uuid) DO UPDATE SET
                    nome_loja=COALESCE(EXCLUDED.nome_loja, lojas_sistema.nome_loja),
                    razao_social=COALESCE(EXCLUDED.razao_social, lojas_sistema.razao_social),
                    documento=COALESCE(EXCLUDED.documento, lojas_sistema.documento),
                    responsavel=COALESCE(EXCLUDED.responsavel, lojas_sistema.responsavel),
                    email=COALESCE(EXCLUDED.email, lojas_sistema.email),
                    whatsapp=COALESCE(EXCLUDED.whatsapp, lojas_sistema.whatsapp),
                    endereco=COALESCE(EXCLUDED.endereco, lojas_sistema.endereco),
                    cidade=COALESCE(EXCLUDED.cidade, lojas_sistema.cidade),
                    estado=COALESCE(EXCLUDED.estado, lojas_sistema.estado),
                    app_version=COALESCE(EXCLUDED.app_version, lojas_sistema.app_version),
                    hardware_id=COALESCE(EXCLUDED.hardware_id, lojas_sistema.hardware_id),
                    chave_licenca=COALESCE(EXCLUDED.chave_licenca, lojas_sistema.chave_licenca),
                    database_mode=COALESCE(EXCLUDED.database_mode, lojas_sistema.database_mode),
                    atualizado_em=NOW()
                RETURNING id, store_uuid
                """,
                (
                    values["store_uuid"], values["nome_loja"], values["razao_social"],
                    values["documento"], values["responsavel"], values["email"],
                    values["whatsapp"], values["endereco"], values["cidade"],
                    values["estado"], values["app_version"], values["hardware_id"],
                    values["chave_licenca"], values["database_mode"],
                ),
            )
        store = cursor.fetchone()
    return {
        "fly_store_id": store["id"],
        "store_uuid": str(store["store_uuid"]),
    }


def parse_datetime_value(value):
    if not value:
        return None
    if isinstance(value, datetime.datetime):
        return value.replace(tzinfo=None)
    try:
        parsed = datetime.datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        return parsed.replace(tzinfo=None)
    except ValueError:
        return None


def parse_date_value(value, default=None):
    if not value:
        return default
    if isinstance(value, datetime.date):
        return value
    try:
        return datetime.datetime.strptime(str(value), "%Y-%m-%d").date()
    except ValueError:
        return default


def parse_money_value(value):
    if value is None or str(value).strip() == "":
        return Decimal("0.00")
    raw = str(value).replace("R$", "").replace(" ", "").strip()
    if "," in raw and "." in raw:
        raw = raw.replace(".", "").replace(",", ".")
    elif "," in raw:
        raw = raw.replace(",", ".")
    try:
        money = Decimal(raw).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError):
        raise ValueError("Valor invalido")
    if money < 0:
        raise ValueError("Valor nao pode ser negativo")
    return money


def format_currency_br(value):
    try:
        number = Decimal(str(value or 0))
    except InvalidOperation:
        number = Decimal("0")
    formatted = f"{number:,.2f}"
    formatted = formatted.replace(",", "X").replace(".", ",").replace("X", ".")
    return f"R$ {formatted}"


def format_percent_br(value):
    try:
        number = Decimal(str(value or 0))
    except InvalidOperation:
        number = Decimal("0")
    sign = "+" if number > 0 else ""
    return f"{sign}{number:.1f}%".replace(".", ",")


@app.template_filter("currency_br")
def currency_br_filter(value):
    return format_currency_br(value)


@app.template_filter("percent_br")
def percent_br_filter(value):
    return format_percent_br(value)


def calculate_growth(current, previous):
    current = Decimal(str(current or 0))
    previous = Decimal(str(previous or 0))
    if previous > 0:
        return ((current - previous) / previous * Decimal("100")).quantize(Decimal("0.1"))
    if current > 0:
        return Decimal("100.0")
    return Decimal("0.0")


def table_exists(conn, table_name):
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT EXISTS (
                SELECT 1 FROM information_schema.tables
                WHERE table_schema = 'public' AND table_name = %s
            )
            """,
            (table_name,),
        )
        return cursor.fetchone()[0]


def column_exists(table_name, column_name, conn=None):
    own_connection = conn is None
    conn = conn or get_db_connection()
    if not conn:
        return False
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT EXISTS (
                    SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'public' AND table_name = %s AND column_name = %s
                )
                """,
                (table_name, column_name),
            )
            return cursor.fetchone()[0]
    finally:
        if own_connection:
            conn.close()


def list_public_tables(conn=None):
    own_connection = conn is None
    conn = conn or get_db_connection()
    if not conn:
        return []
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT table_name
                FROM information_schema.tables
                WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
                ORDER BY table_name
                """
            )
            return [row[0] for row in cursor.fetchall()]
    finally:
        if own_connection:
            conn.close()


def get_table_columns(conn, table_name):
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT column_name
            FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = %s
            ORDER BY ordinal_position
            """,
            (table_name,),
        )
        return [row[0] for row in cursor.fetchall()]


def count_table(conn, table_name):
    if not table_exists(conn, table_name):
        return 0
    with conn.cursor() as cursor:
        cursor.execute(sql.SQL("SELECT COUNT(*) FROM {}").format(sql.Identifier(table_name)))
        return cursor.fetchone()[0] or 0


def log_server_event(tipo, entidade=None, entidade_id=None, mensagem=None, payload_json=None, conn=None):
    own_connection = conn is None
    conn = conn or get_db_connection()
    if not conn:
        return False
    try:
        if not table_exists(conn, "eventos_servidor"):
            return
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO eventos_servidor (tipo, entidade, entidade_id, mensagem, payload_json)
                VALUES (%s, %s, %s, %s, %s)
                """,
                (tipo, entidade, entidade_id, mensagem, Json(payload_json or {})),
            )
        if own_connection:
            conn.commit()
    except Exception as exc:
        if own_connection:
            conn.rollback()
        print(f"Erro ao registrar evento: {exc}")
    finally:
        if own_connection:
            conn.close()


def is_safe_child_path(base_path, candidate_path):
    base = Path(base_path).resolve()
    candidate = Path(candidate_path).resolve()
    try:
        candidate.relative_to(base)
        return True
    except ValueError:
        return False


def find_cliente_by_documento_or_license(conn, loja_documento=None, chave_licenca=None, hardware_id=None):
    cliente_id = None
    licenca_id = None
    documento_normalizado = normalize_document(loja_documento)

    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        if documento_normalizado:
            cursor.execute(
                """
                SELECT id
                FROM clientes
                WHERE regexp_replace(COALESCE(documento, ''), '\\D', '', 'g') = %s
                LIMIT 1
                """,
                (documento_normalizado,),
            )
            cliente = cursor.fetchone()
            if cliente:
                cliente_id = cliente["id"]

        if chave_licenca:
            cursor.execute(
                "SELECT id, cliente_id FROM licencas WHERE chave_licenca = %s LIMIT 1",
                (chave_licenca,),
            )
            licenca = cursor.fetchone()
            if licenca:
                licenca_id = licenca["id"]
                if not cliente_id:
                    cliente_id = licenca["cliente_id"]

        if hardware_id and not licenca_id:
            cursor.execute(
                "SELECT id, cliente_id FROM licencas WHERE hardware_id = %s LIMIT 1",
                (hardware_id,),
            )
            licenca = cursor.fetchone()
            if licenca:
                licenca_id = licenca["id"]
                if not cliente_id:
                    cliente_id = licenca["cliente_id"]

    return cliente_id, licenca_id


def normalize_catalog_plan(plano):
    plano = str(plano or "FREE").upper().strip()
    return plano if plano in {"FREE", "STARTER", "PRO"} else "FREE"


def get_catalog_plan_limits(plano):
    plano = normalize_catalog_plan(plano)
    if plano == "PRO":
        return {
            "plano": "PRO",
            "max_veiculos": 60,
            "max_fotos_por_veiculo": 10,
            "modelos_liberados": [1, 2, 3, 4, 5, 6],
            "marca_gestup": False,
            "valor_adicional": Decimal("39.90"),
        }
    if plano == "STARTER":
        return {
            "plano": "STARTER",
            "max_veiculos": 25,
            "max_fotos_por_veiculo": 6,
            "modelos_liberados": [1, 2, 3],
            "marca_gestup": True,
            "valor_adicional": Decimal("19.90"),
        }
    return {
        "plano": "FREE",
        "max_veiculos": 10,
        "max_fotos_por_veiculo": 3,
        "modelos_liberados": [1],
        "marca_gestup": True,
        "valor_adicional": Decimal("0.00"),
    }


def get_catalog_additional_value(plano):
    return get_catalog_plan_limits(plano)["valor_adicional"]


def get_license_base_monthly_value(licenca):
    if not licenca:
        return Decimal("0.00")
    valor = Decimal(str(licenca.get("valor") or 0)).quantize(Decimal("0.01"))
    plano = str(licenca.get("plano") or "").upper()
    if plano == "ANUAL":
        return (valor / Decimal("12")).quantize(Decimal("0.01"))
    if plano == "VITALICIO":
        return Decimal("0.00")
    return valor


def get_total_monthly_value_with_catalog(licenca):
    return get_license_base_monthly_value(licenca)


def is_license_active(licenca):
    if not licenca:
        return False
    status = str(licenca.get("status") or "").upper()
    if status == "INATIVA":
        return False
    if status not in {"ATIVA", "EXPIRADA"}:
        return False
    if str(licenca.get("plano") or "").upper() == "VITALICIO":
        return True
    expiration = license_expiration_date(licenca)
    if not expiration:
        return False
    return not is_license_expired(licenca)


def get_catalog_public_url(slug):
    return f"{CATALOG_PUBLIC_BASE_URL.rstrip('/')}/catalogo/{slug}"


def get_catalog_media_url(relative_path):
    if not relative_path:
        return ""
    return f"{CATALOG_PUBLIC_BASE_URL.rstrip('/')}/catalogo-media/{str(relative_path).lstrip('/')}"


def catalog_limits_public(plano):
    limits = get_catalog_plan_limits(plano)
    return {
        "max_veiculos": limits["max_veiculos"],
        "max_fotos_por_veiculo": limits["max_fotos_por_veiculo"],
        "modelos_liberados": limits["modelos_liberados"],
        "marca_gestup": limits["marca_gestup"],
        "valor_adicional": float(limits["valor_adicional"]),
    }


def bool_from_db(value):
    if value is None:
        return False
    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "t", "yes", "sim", "s", "on"}
    return bool(value)


def make_catalog_slug(conn, nome_loja, catalogo_id=None):
    base = secure_filename(str(nome_loja or "catalogo").lower().replace(" ", "-")).strip("-_")
    base = re.sub(r"[^a-z0-9_-]+", "", base) or f"catalogo-{uuid.uuid4().hex[:6]}"
    candidate = base[:70]
    suffix = 1
    with conn.cursor() as cursor:
        while True:
            if catalogo_id:
                cursor.execute("SELECT id FROM catalogos WHERE slug = %s AND id <> %s LIMIT 1", (candidate, catalogo_id))
            else:
                cursor.execute("SELECT id FROM catalogos WHERE slug = %s LIMIT 1", (candidate,))
            if not cursor.fetchone():
                return candidate
            suffix += 1
            candidate = f"{base[:60]}-{suffix}"


def get_catalog_storage_dir():
    return ensure_storage_dirs() / "catalogos"


def get_catalog_client_dir(cliente_id):
    base = get_catalog_storage_dir() / f"cliente_{int(cliente_id)}"
    for folder in ("logo", "veiculos", "share_cards"):
        (base / folder).mkdir(parents=True, exist_ok=True)
    return base


def catalog_relative_path(path):
    root = get_data_dir().resolve()
    path = Path(path).resolve()
    try:
        return str(path.relative_to(root)).replace("\\", "/")
    except ValueError:
        return ""


def catalog_absolute_path(relative_path):
    return (get_data_dir() / str(relative_path or "").lstrip("/")).resolve()


def mask_plate(value):
    raw = re.sub(r"[^A-Za-z0-9]", "", str(value or "")).upper()
    if len(raw) <= 3:
        return raw
    return raw[:3] + "***"


def find_catalog_identity(conn, payload, require_active_license=True):
    chave = (payload or {}).get("chave_licenca") or ""
    documento = normalize_document((payload or {}).get("cliente_documento") or (payload or {}).get("loja_documento"))
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        params = []
        where = []
        if chave:
            where.append("l.chave_licenca = %s")
            params.append(chave)
        if documento:
            where.append("regexp_replace(COALESCE(c.documento, ''), '\\D', '', 'g') = %s")
            params.append(documento)
        if not where:
            raise ValueError("Documento ou chave de licenca obrigatorios.")
        cursor.execute(
            f"""
            SELECT
                c.id AS cliente_id, c.nome AS cliente_nome, c.documento AS cliente_documento,
                c.email AS cliente_email, c.telefone AS cliente_telefone,
                l.*
            FROM licencas l
            JOIN clientes c ON c.id = l.cliente_id
            WHERE ({' OR '.join(where)})
            ORDER BY
                CASE WHEN l.status = 'ATIVA' THEN 0 ELSE 1 END,
                l.data_expiracao DESC NULLS LAST,
                l.id DESC
            LIMIT 1
            """,
            params,
        )
        row = cursor.fetchone()
    if not row:
        raise ValueError("Licenca do cliente nao encontrada.")
    licenca = dict(row)
    cliente = {
        "id": row["cliente_id"],
        "nome": row["cliente_nome"],
        "documento": row["cliente_documento"],
        "email": row.get("cliente_email"),
        "telefone": row.get("cliente_telefone"),
    }
    if require_active_license and not is_license_active(licenca):
        raise ValueError("Catalogo disponivel apenas para licencas ativas em modo servidor.")
    return cliente, licenca


def get_catalog_by_license(conn, licenca_id=None, cliente_id=None):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        if licenca_id:
            cursor.execute("SELECT * FROM catalogos WHERE licenca_id = %s ORDER BY id DESC LIMIT 1", (licenca_id,))
        else:
            cursor.execute("SELECT * FROM catalogos WHERE cliente_id = %s ORDER BY id DESC LIMIT 1", (cliente_id,))
        return cursor.fetchone()


def update_license_catalog_plan(conn, licenca_id, plano):
    plano = normalize_catalog_plan(plano)
    limits = get_catalog_plan_limits(plano)
    with conn.cursor() as cursor:
        cursor.execute(
            """
            UPDATE licencas
            SET vitrine_habilitada = TRUE,
                vitrine_plano = %s,
                vitrine_valor_adicional = %s,
                vitrine_status = 'ativo',
                vitrine_atualizado_em = NOW()
            WHERE id = %s
            """,
            (plano, limits["valor_adicional"], licenca_id),
        )
        cursor.execute(
            """
            UPDATE catalogos
            SET plano = %s,
                status_pagamento = 'ativo',
                atualizado_em = NOW()
            WHERE licenca_id = %s
            """,
            (plano, licenca_id),
        )
    log_server_event(
        "catalogo_plano_atualizado",
        "licencas",
        licenca_id,
        f"Plano de catalogo alterado para {plano}",
        {"plano": plano, "valor_adicional": float(limits["valor_adicional"])},
        conn=conn,
    )
    return limits


def sync_catalog_payment_status_from_license(conn, licenca_id, payment_status):
    return


def create_or_update_catalog(conn, cliente, licenca, payload):
    existing = get_catalog_by_license(conn, licenca.get("id"), cliente.get("id"))
    current_plan = normalize_catalog_plan(licenca.get("vitrine_plano") if licenca.get("vitrine_plano") != "NONE" else "FREE")
    if not existing and not bool_from_db(licenca.get("vitrine_habilitada")):
        current_plan = "FREE"
        update_license_catalog_plan(conn, licenca["id"], "FREE")
        licenca["vitrine_habilitada"] = True
        licenca["vitrine_plano"] = "FREE"
        licenca["vitrine_status"] = "ativo"
        licenca["vitrine_valor_adicional"] = Decimal("0.00")

    limits = get_catalog_plan_limits(current_plan)
    modelo = int(payload.get("modelo_catalogo") or (existing or {}).get("modelo_catalogo") or 1)
    if modelo not in limits["modelos_liberados"]:
        modelo = limits["modelos_liberados"][0]
    nome_loja = (payload.get("nome_loja") or (existing or {}).get("nome_loja") or cliente.get("nome") or "Catalogo").strip()
    slug = (existing or {}).get("slug") or make_catalog_slug(conn, nome_loja)
    fields = {
        "nome_loja": nome_loja,
        "telefone_whatsapp": payload.get("telefone_whatsapp") or (existing or {}).get("telefone_whatsapp") or cliente.get("telefone"),
        "cidade": payload.get("cidade") or (existing or {}).get("cidade"),
        "estado": payload.get("estado") or (existing or {}).get("estado"),
        "endereco": payload.get("endereco") or (existing or {}).get("endereco"),
        "descricao": payload.get("descricao") or (existing or {}).get("descricao"),
        "modelo_catalogo": modelo,
        "cor_primaria": payload.get("cor_primaria") or (existing or {}).get("cor_primaria") or "#0d6efd",
        "cor_secundaria": payload.get("cor_secundaria") or (existing or {}).get("cor_secundaria") or "#212529",
    }
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        if existing:
            cursor.execute(
                """
                UPDATE catalogos
                SET nome_loja=%s, telefone_whatsapp=%s, cidade=%s, estado=%s, endereco=%s,
                    descricao=%s, modelo_catalogo=%s, cor_primaria=%s, cor_secundaria=%s,
                    plano=%s, atualizado_em=NOW()
                WHERE id=%s
                RETURNING *
                """,
                (
                    fields["nome_loja"], fields["telefone_whatsapp"], fields["cidade"], fields["estado"],
                    fields["endereco"], fields["descricao"], fields["modelo_catalogo"], fields["cor_primaria"],
                    fields["cor_secundaria"], current_plan, existing["id"],
                ),
            )
        else:
            cursor.execute(
                """
                INSERT INTO catalogos
                    (cliente_id, licenca_id, slug, nome_loja, telefone_whatsapp, cidade, estado,
                     endereco, descricao, plano, status_pagamento, catalogo_online, modelo_catalogo,
                     cor_primaria, cor_secundaria, atualizado_em)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 'ativo', TRUE, %s, %s, %s, NOW())
                RETURNING *
                """,
                (
                    cliente["id"], licenca["id"], slug, fields["nome_loja"], fields["telefone_whatsapp"],
                    fields["cidade"], fields["estado"], fields["endereco"], fields["descricao"], current_plan,
                    fields["modelo_catalogo"], fields["cor_primaria"], fields["cor_secundaria"],
                ),
            )
        catalogo = cursor.fetchone()
    return catalogo


def is_catalog_active(catalogo, licenca=None):
    if not catalogo:
        return False, "Catalogo nao encontrado."
    if not bool_from_db(catalogo.get("catalogo_online")):
        return False, "Catalogo offline por configuracao."
    if str(catalogo.get("status_pagamento") or "").lower() != "ativo":
        return False, "Catalogo offline por pendencia de pagamento."
    if licenca:
        if not bool_from_db(licenca.get("vitrine_habilitada")):
            return False, "Vitrine nao habilitada na licenca."
        if str(licenca.get("vitrine_plano") or "NONE").upper() == "NONE":
            return False, "Vitrine sem plano ativo."
        if str(licenca.get("vitrine_status") or "").lower() != "ativo":
            return False, "Vitrine inativa na licenca."
        if not is_license_active(licenca):
            return False, "Licenca inativa ou vencida."
    return True, "Catalogo online."


def get_catalog_license(conn, catalogo):
    if not catalogo or not catalogo.get("licenca_id"):
        return None
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT * FROM licencas WHERE id = %s", (catalogo["licenca_id"],))
        return cursor.fetchone()


def catalog_response_payload(conn, catalogo, licenca=None):
    licenca = licenca or get_catalog_license(conn, catalogo)
    active, motivo = is_catalog_active(catalogo, licenca)
    limits = get_catalog_plan_limits(catalogo.get("plano") or (licenca or {}).get("vitrine_plano"))
    with conn.cursor() as cursor:
        cursor.execute(
            "SELECT COUNT(*) FROM catalogo_veiculos WHERE catalogo_id = %s AND status = 'disponivel'",
            (catalogo["id"],),
        )
        publicados = cursor.fetchone()[0] or 0
    return {
        "ok": True,
        "catalogo_id": catalogo["id"],
        "slug": catalogo["slug"],
        "url": get_catalog_public_url(catalogo["slug"]),
        "url_catalogo": get_catalog_public_url(catalogo["slug"]),
        "plano": catalogo.get("plano") or "FREE",
        "vitrine_habilitada": bool_from_db((licenca or {}).get("vitrine_habilitada")),
        "vitrine_status": (licenca or {}).get("vitrine_status") or "inativo",
        "catalogo_online": active,
        "status_pagamento": catalogo.get("status_pagamento") or "inativo",
        "licenca_status": (licenca or {}).get("status"),
        "valor_adicional": float(limits["valor_adicional"]),
        "limites": catalog_limits_public(catalogo.get("plano")),
        "max_veiculos": limits["max_veiculos"],
        "max_fotos_por_veiculo": limits["max_fotos_por_veiculo"],
        "modelo_catalogo": catalogo.get("modelo_catalogo") or 1,
        "publicados": publicados,
        "motivo": motivo,
    }


def allowed_catalog_image(filename):
    return allowed_file(filename, ALLOWED_CATALOG_IMAGE_EXTENSIONS)


def optimize_catalog_image(file_storage, destination_path, thumb_path):
    destination_path = Path(destination_path)
    thumb_path = Path(thumb_path)
    destination_path.parent.mkdir(parents=True, exist_ok=True)
    thumb_path.parent.mkdir(parents=True, exist_ok=True)
    if Image is None:
        file_storage.save(destination_path)
        shutil.copy2(destination_path, thumb_path)
        return destination_path.stat().st_size

    file_storage.stream.seek(0)
    image = Image.open(file_storage.stream)
    image = ImageOps.exif_transpose(image).convert("RGB")
    image.thumbnail((1280, 1280), Image.LANCZOS)
    image.save(destination_path, "WEBP", quality=82, method=6)

    thumb = image.copy()
    thumb.thumbnail((400, 400), Image.LANCZOS)
    thumb.save(thumb_path, "WEBP", quality=76, method=6)
    return destination_path.stat().st_size


def save_catalog_image(file_storage, cliente_id, veiculo_id, order_index):
    if not file_storage or not file_storage.filename:
        return None
    if not allowed_catalog_image(file_storage.filename):
        raise ValueError("Formato de imagem nao permitido.")
    try:
        position = file_storage.stream.tell()
        file_storage.stream.seek(0, os.SEEK_END)
        size = file_storage.stream.tell()
        file_storage.stream.seek(position)
        if size > CATALOG_MAX_IMAGE_BYTES:
            raise ValueError("Imagem excede o tamanho maximo permitido.")
    except (OSError, AttributeError):
        pass
    client_dir = get_catalog_client_dir(cliente_id)
    vehicle_dir = client_dir / "veiculos" / f"veiculo_{int(veiculo_id)}"
    thumb_dir = get_catalog_storage_dir() / "thumbs" / f"cliente_{int(cliente_id)}" / f"veiculo_{int(veiculo_id)}"
    name = f"foto_{int(order_index) + 1}.webp"
    destination = vehicle_dir / name
    thumb = thumb_dir / f"thumb_{int(order_index) + 1}.webp"
    tamanho = optimize_catalog_image(file_storage, destination, thumb)
    return {
        "caminho_arquivo": catalog_relative_path(destination),
        "caminho_thumb": catalog_relative_path(thumb),
        "tamanho_bytes": tamanho,
    }


def delete_vehicle_images(conn, veiculo_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT caminho_arquivo, caminho_thumb FROM catalogo_fotos WHERE veiculo_id = %s", (veiculo_id,))
        rows = cursor.fetchall()
    for row in rows:
        for key in ("caminho_arquivo", "caminho_thumb"):
            path = catalog_absolute_path(row.get(key))
            if path and is_safe_child_path(get_data_dir(), path) and path.exists():
                try:
                    path.unlink()
                except OSError:
                    pass


def calculate_catalog_storage_usage(catalogo_id):
    conn = get_db_connection()
    if not conn:
        return 0
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT cliente_id FROM catalogos WHERE id = %s", (catalogo_id,))
            row = cursor.fetchone()
            if not row:
                return 0
        return calculate_dir_size(get_catalog_client_dir(row["cliente_id"]))
    finally:
        conn.close()


def register_catalog_event(catalogo_id, veiculo_id=None, tipo_evento="catalogo_view", origem=None):
    conn = get_db_connection()
    if not conn:
        return
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO catalogo_estatisticas (catalogo_id, veiculo_id, tipo_evento, ip, user_agent, origem)
                VALUES (%s, %s, %s, %s, %s, %s)
                """,
                (catalogo_id, veiculo_id, tipo_evento, get_client_ip(), request.headers.get("User-Agent"), origem),
            )
        conn.commit()
    except Exception as exc:
        conn.rollback()
        print(f"Erro ao registrar estatistica de catalogo: {exc}")
    finally:
        conn.close()


def get_vehicle_stats(conn, veiculo_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            """
            SELECT
                COUNT(*) FILTER (WHERE tipo_evento = 'veiculo_view') AS views,
                COUNT(*) FILTER (WHERE tipo_evento = 'whatsapp_click') AS whatsapp_clicks
            FROM catalogo_estatisticas
            WHERE veiculo_id = %s
            """,
            (veiculo_id,),
        )
        return cursor.fetchone() or {"views": 0, "whatsapp_clicks": 0}


def get_catalog_stats(catalogo_id):
    conn = get_db_connection()
    if not conn:
        return {}
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT
                    COUNT(*) FILTER (WHERE tipo_evento = 'catalogo_view') AS acessos_catalogo,
                    COUNT(*) FILTER (WHERE tipo_evento = 'whatsapp_click') AS cliques_whatsapp,
                    COUNT(*) FILTER (WHERE tipo_evento = 'compartilhar_click') AS compartilhar_clicks
                FROM catalogo_estatisticas
                WHERE catalogo_id = %s
                """,
                (catalogo_id,),
            )
            totals = cursor.fetchone() or {}
            cursor.execute(
                """
                SELECT
                    v.id,
                    v.veiculo_local_id,
                    v.titulo,
                    v.preco,
                    v.status,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento = 'veiculo_view') AS views,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento = 'whatsapp_click') AS whatsapp_clicks
                FROM catalogo_veiculos v
                LEFT JOIN catalogo_estatisticas e ON e.veiculo_id = v.id
                WHERE v.catalogo_id = %s
                GROUP BY v.id
                ORDER BY views DESC, v.id DESC
                """,
                (catalogo_id,),
            )
            vehicles = cursor.fetchall()
        available = [v for v in vehicles if str(v.get("status")) == "disponivel"]
        most = max(available or vehicles, key=lambda item: item.get("views") or 0, default=None)
        least = min(available or vehicles, key=lambda item: item.get("views") or 0, default=None)
        return {
            "ok": True,
            "acessos_catalogo": totals.get("acessos_catalogo") or 0,
            "cliques_whatsapp": totals.get("cliques_whatsapp") or 0,
            "compartilhar_clicks": totals.get("compartilhar_clicks") or 0,
            "veiculo_mais_visualizado": most,
            "veiculo_menos_visualizado": least,
            "mais_visualizado": most,
            "menos_visualizado": least,
            "vehicles": vehicles,
            "veiculos": vehicles,
        }
    finally:
        conn.close()


def get_most_viewed_vehicle(catalogo_id):
    return (get_catalog_stats(catalogo_id) or {}).get("veiculo_mais_visualizado")


def get_least_viewed_vehicle(catalogo_id):
    return (get_catalog_stats(catalogo_id) or {}).get("veiculo_menos_visualizado")


def get_whatsapp_clicks(catalogo_id):
    return (get_catalog_stats(catalogo_id) or {}).get("cliques_whatsapp", 0)


def get_catalog_access_count(catalogo_id):
    return (get_catalog_stats(catalogo_id) or {}).get("acessos_catalogo", 0)


def generate_catalog_share_card(catalogo_id, modelo=1):
    conn = get_db_connection()
    if not conn:
        raise RuntimeError("Banco indisponivel.")
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM catalogos WHERE id = %s", (catalogo_id,))
            catalogo = cursor.fetchone()
            if not catalogo:
                raise ValueError("Catalogo nao encontrado.")
            cursor.execute(
                """
                SELECT v.*, f.caminho_thumb, f.caminho_arquivo
                FROM catalogo_veiculos v
                LEFT JOIN LATERAL (
                    SELECT caminho_thumb, caminho_arquivo
                    FROM catalogo_fotos
                    WHERE veiculo_id = v.id
                    ORDER BY ordem ASC, id ASC
                    LIMIT 1
                ) f ON TRUE
                WHERE v.catalogo_id = %s AND v.status = 'disponivel'
                ORDER BY v.destaque DESC, v.ordem ASC, v.publicado_em DESC
                LIMIT 6
                """,
                (catalogo_id,),
            )
            vehicles = cursor.fetchall()
    finally:
        conn.close()

    client_dir = get_catalog_client_dir(catalogo["cliente_id"]) / "share_cards"
    filename = f"catalogo_{catalogo_id}_{datetime.datetime.now().strftime('%Y%m%d%H%M%S')}.jpg"
    output = client_dir / filename
    catalog_url = get_catalog_public_url(catalogo["slug"])
    if Image is None:
        output.write_text(f"{catalogo['nome_loja']}\n{catalog_url}\n", encoding="utf-8")
        return {
            "ok": True,
            "image_url": get_catalog_media_url(catalog_relative_path(output)),
            "catalog_url": catalog_url,
            "whatsapp_message": f"Veja nosso catalogo online: {catalog_url}",
        }

    width, height = 1200, 1200
    bg = Image.new("RGB", (width, height), "#f8fafc")
    draw = ImageDraw.Draw(bg)
    primary = catalogo.get("cor_primaria") or "#0d6efd"
    draw.rectangle([0, 0, width, 190], fill=primary)
    title_font = ImageFont.load_default()
    text_font = ImageFont.load_default()
    draw.text((55, 44), str(catalogo.get("nome_loja") or "Catalogo"), fill="white", font=title_font)
    draw.text((55, 92), "Veja nossos veiculos disponiveis", fill="white", font=text_font)

    card_w, card_h = 340, 250
    positions = [(55, 245), (430, 245), (805, 245), (55, 560), (430, 560), (805, 560)]
    for vehicle, (x, y) in zip(vehicles, positions):
        draw.rounded_rectangle([x, y, x + card_w, y + card_h], radius=14, fill="white", outline="#dbe3ef")
        image_path = catalog_absolute_path(vehicle.get("caminho_thumb") or vehicle.get("caminho_arquivo"))
        if image_path and image_path.exists():
            try:
                img = Image.open(image_path).convert("RGB")
                img.thumbnail((card_w, 130), Image.LANCZOS)
                bg.paste(img, (x + int((card_w - img.width) / 2), y + 12))
            except Exception:
                pass
        draw.text((x + 18, y + 155), str(vehicle.get("titulo") or "")[:34], fill="#0f172a", font=text_font)
        price = vehicle.get("preco_texto") or format_currency_br(vehicle.get("preco"))
        draw.text((x + 18, y + 190), str(price), fill=primary, font=text_font)
        details = " | ".join([str(v) for v in [vehicle.get("ano_modelo"), vehicle.get("km"), vehicle.get("cor")] if v])
        draw.text((x + 18, y + 220), details[:42], fill="#64748b", font=text_font)

    if qrcode:
        qr = qrcode.make(catalog_url).resize((180, 180))
        bg.paste(qr.convert("RGB"), (55, 955))
        draw.text((260, 990), "Clique e fale no WhatsApp", fill="#0f172a", font=text_font)
        draw.text((260, 1022), catalog_url[:82], fill="#64748b", font=text_font)
    else:
        draw.text((55, 1000), f"Acesse: {catalog_url}", fill="#0f172a", font=text_font)
    bg.save(output, "JPEG", quality=88, optimize=True)
    register_catalog_event(catalogo_id, None, "compartilhar_click", "share_card")
    return {
        "ok": True,
        "image_url": get_catalog_media_url(catalog_relative_path(output)),
        "catalog_url": catalog_url,
        "whatsapp_message": f"Veja nosso catalogo online com veiculos disponiveis: {catalog_url}",
    }


def get_period_dates(periodo="mes_atual", start_date=None, end_date=None):
    today = business_today()
    first_day = today.replace(day=1)
    if periodo == "mes_anterior":
        end = first_day - datetime.timedelta(days=1)
        start = end.replace(day=1)
    elif periodo == "ultimos_3_meses":
        start = (first_day - datetime.timedelta(days=62)).replace(day=1)
        end = today
    elif periodo == "ultimos_6_meses":
        start = (first_day - datetime.timedelta(days=155)).replace(day=1)
        end = today
    elif periodo == "ano_atual":
        start = today.replace(month=1, day=1)
        end = today
    elif periodo == "personalizado":
        start = start_date or first_day
        end = end_date or today
    else:
        start = first_day
        end = today
    if end < start:
        start, end = end, start
    return start, end


def previous_period_dates(start, end):
    days = (end - start).days + 1
    previous_end = start - datetime.timedelta(days=1)
    previous_start = previous_end - datetime.timedelta(days=days - 1)
    return previous_start, previous_end


def get_payment_table_info(conn):
    candidates = ["pagamentos", "pagamentos_servidor"]
    for table_name in candidates:
        if not table_exists(conn, table_name):
            continue
        if not column_exists(table_name, "valor", conn):
            continue
        if column_exists(table_name, "data_pagamento", conn):
            return table_name, "data_pagamento"
        if column_exists(table_name, "data", conn):
            return table_name, "data"
    return None, None


def sum_payments_between(conn, start, end):
    table_name, date_column = get_payment_table_info(conn)
    if not table_name:
        return Decimal("0")

    where_parts = [sql.SQL("{} BETWEEN %s AND %s").format(sql.Identifier(date_column))]
    params = [start, end]
    if column_exists(table_name, "status", conn):
        where_parts.append(sql.SQL("(status IS NULL OR LOWER(status) NOT IN ('cancelado', 'estornado'))"))

    query = sql.SQL("SELECT COALESCE(SUM(valor), 0) FROM {} WHERE ").format(sql.Identifier(table_name))
    query += sql.SQL(" AND ").join(where_parts)
    with conn.cursor() as cursor:
        cursor.execute(query, params)
        return Decimal(str(cursor.fetchone()[0] or 0))


def estimate_monthly_license_revenue(conn):
    if not column_exists("licencas", "valor", conn):
        return Decimal("0")
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT COALESCE(SUM(
                CASE
                    WHEN plano = 'MENSAL' THEN valor
                    WHEN plano = 'ANUAL' THEN valor / 12.0
                    WHEN plano = 'VITALICIO' THEN 0
                    ELSE 0
                END
            ), 0)
            FROM licencas
            WHERE status = 'ATIVA'
            """
        )
        return Decimal(str(cursor.fetchone()[0] or 0))


def get_catalog_financial_summary(conn):
    empty = {
        "total_catalogos": 0,
        "catalogos_ativos": 0,
        "catalogos_offline": 0,
        "catalogos_free": 0,
        "catalogos_starter": 0,
        "catalogos_pro": 0,
        "receita_adicional_estimada": Decimal("0.00"),
        "acessos_totais": 0,
        "cliques_whatsapp": 0,
        "plano_mais_usado": "-",
    }
    return empty


def revenue_for_period(conn, start, end):
    revenue = sum_payments_between(conn, start, end)
    if revenue > 0:
        return revenue
    return estimate_monthly_license_revenue(conn)


def expenses_for_period(conn, start, end):
    if not table_exists(conn, "gastos_servidor"):
        return Decimal("0")
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT COALESCE(SUM(valor), 0)
            FROM gastos_servidor
            WHERE data_gasto BETWEEN %s AND %s
            """,
            (start, end),
        )
        return Decimal(str(cursor.fetchone()[0] or 0))


def clients_created_between(conn, start, end):
    if not column_exists("clientes", "data_criacao", conn):
        return 0
    with conn.cursor() as cursor:
        cursor.execute(
            "SELECT COUNT(*) FROM clientes WHERE data_criacao BETWEEN %s AND %s",
            (start, end),
        )
        return cursor.fetchone()[0] or 0


def get_announcements_summary(conn=None):
    own_connection = conn is None
    conn = conn or get_db_connection()
    empty = {
        "ativos": 0,
        "visualizacoes": 0,
        "vistos": 0,
        "cliques": 0,
        "encerrando_hoje": 0,
        "mais_visto": None,
    }
    if not conn:
        return empty
    try:
        if not table_exists(conn, "anuncios_remotos"):
            return empty
        today = business_today()
        tomorrow = today + datetime.timedelta(days=1)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT COUNT(*) AS total
                FROM anuncios_remotos
                WHERE status = 'ativo'
                  AND data_inicio <= NOW()
                  AND data_fim >= NOW()
                """
            )
            empty["ativos"] = cursor.fetchone()["total"] or 0

            cursor.execute(
                """
                SELECT
                    COUNT(*) FILTER (WHERE tipo_evento = 'exibido') AS visualizacoes,
                    COUNT(*) FILTER (WHERE tipo_evento = 'visto') AS vistos,
                    COUNT(*) FILTER (WHERE tipo_evento IN ('clique_whatsapp', 'clique_link')) AS cliques
                FROM anuncio_eventos
                """
            )
            event_stats = cursor.fetchone() or {}
            empty["visualizacoes"] = event_stats.get("visualizacoes") or 0
            empty["vistos"] = event_stats.get("vistos") or 0
            empty["cliques"] = event_stats.get("cliques") or 0

            cursor.execute(
                """
                SELECT COUNT(*) AS total
                FROM anuncios_remotos
                WHERE status = 'ativo'
                  AND data_fim >= %s
                  AND data_fim < %s
                """,
                (today, tomorrow),
            )
            empty["encerrando_hoje"] = cursor.fetchone()["total"] or 0

            cursor.execute(
                """
                SELECT a.id, a.titulo, COUNT(e.id) AS visualizacoes
                FROM anuncios_remotos a
                LEFT JOIN anuncio_eventos e ON e.anuncio_id = a.id AND e.tipo_evento = 'exibido'
                GROUP BY a.id, a.titulo
                ORDER BY visualizacoes DESC, a.id DESC
                LIMIT 1
                """
            )
            empty["mais_visto"] = cursor.fetchone()
        return empty
    finally:
        if own_connection:
            conn.close()


def get_financial_summary(periodo="mes_atual", start_date=None, end_date=None):
    start, end = get_period_dates(periodo, start_date, end_date)
    previous_start, previous_end = previous_period_dates(start, end)
    conn = get_db_connection()
    empty_summary = {
        "periodo_inicio": start,
        "periodo_fim": end,
        "receita_mes_atual": Decimal("0"),
        "receita_mes_anterior": Decimal("0"),
        "gastos_mes_atual": Decimal("0"),
        "gastos_mes_anterior": Decimal("0"),
        "lucro_estimado_mes_atual": Decimal("0"),
        "lucro_estimado_mes_anterior": Decimal("0"),
        "crescimento_receita_percentual": Decimal("0"),
        "crescimento_clientes_percentual": Decimal("0"),
        "crescimento_lucro_percentual": Decimal("0"),
        "ticket_medio": Decimal("0"),
        "total_clientes": 0,
        "clientes_ativos": 0,
        "licencas_ativas": 0,
        "receita_total": Decimal("0"),
        "contratos_recebidos": 0,
        "contratos_recebidos_mes": 0,
        "ultimo_backup": None,
        "catalogos": {
            "total_catalogos": 0,
            "catalogos_ativos": 0,
            "catalogos_offline": 0,
            "catalogos_free": 0,
            "catalogos_starter": 0,
            "catalogos_pro": 0,
            "receita_adicional_estimada": Decimal("0.00"),
            "acessos_totais": 0,
            "cliques_whatsapp": 0,
            "plano_mais_usado": "-",
        },
    }
    if not conn:
        return empty_summary

    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT COUNT(*) AS total FROM clientes")
            total_clientes = cursor.fetchone()["total"] or 0

            cursor.execute("SELECT COUNT(*) AS total FROM licencas WHERE status = 'ATIVA'")
            licencas_ativas = cursor.fetchone()["total"] or 0

            cursor.execute("SELECT COUNT(DISTINCT cliente_id) AS total FROM licencas WHERE status = 'ATIVA'")
            clientes_ativos = cursor.fetchone()["total"] or 0

            receita_atual = revenue_for_period(conn, start, end)
            receita_anterior = revenue_for_period(conn, previous_start, previous_end)
            gastos_atual = expenses_for_period(conn, start, end)
            gastos_anterior = expenses_for_period(conn, previous_start, previous_end)
            lucro_atual = receita_atual - gastos_atual
            lucro_anterior = receita_anterior - gastos_anterior

            table_name, _ = get_payment_table_info(conn)
            receita_total = Decimal("0")
            if table_name:
                cursor.execute(sql.SQL("SELECT COALESCE(SUM(valor), 0) AS total FROM {}").format(sql.Identifier(table_name)))
                receita_total = Decimal(str(cursor.fetchone()["total"] or 0))
            if receita_total == 0:
                receita_total = receita_atual

            clientes_atual = clients_created_between(conn, start, end)
            clientes_anterior = clients_created_between(conn, previous_start, previous_end)

            contratos_recebidos = 0
            contratos_recebidos_mes = 0
            if table_exists(conn, "contratos_digitais"):
                cursor.execute("SELECT COUNT(*) AS total FROM contratos_digitais")
                contratos_recebidos = cursor.fetchone()["total"] or 0
                cursor.execute(
                    """
                    SELECT COUNT(*) AS total
                    FROM contratos_digitais
                    WHERE data_recebimento::date BETWEEN %s AND %s
                    """,
                    (start, end),
                )
                contratos_recebidos_mes = cursor.fetchone()["total"] or 0

            ultimo_backup = None
            if table_exists(conn, "backups_servidor"):
                cursor.execute("SELECT * FROM backups_servidor ORDER BY criado_em DESC LIMIT 1")
                ultimo_backup = cursor.fetchone()

            catalog_finance = get_catalog_financial_summary(conn)

            return {
                "periodo_inicio": start,
                "periodo_fim": end,
                "total_clientes": total_clientes,
                "clientes_ativos": clientes_ativos,
                "licencas_ativas": licencas_ativas,
                "receita_mes_atual": receita_atual,
                "receita_mes_anterior": receita_anterior,
                "receita_total": receita_total,
                "gastos_mes_atual": gastos_atual,
                "gastos_mes_anterior": gastos_anterior,
                "lucro_estimado_mes_atual": lucro_atual,
                "lucro_estimado_mes_anterior": lucro_anterior,
                "crescimento_receita_percentual": calculate_growth(receita_atual, receita_anterior),
                "crescimento_clientes_percentual": calculate_growth(clientes_atual, clientes_anterior),
                "crescimento_lucro_percentual": calculate_growth(lucro_atual, lucro_anterior),
                "ticket_medio": (receita_atual / clientes_ativos).quantize(Decimal("0.01")) if clientes_ativos else Decimal("0"),
                "contratos_recebidos": contratos_recebidos,
                "contratos_recebidos_mes": contratos_recebidos_mes,
                "ultimo_backup": ultimo_backup,
                "catalogos": catalog_finance,
            }
    finally:
        conn.close()


def get_monthly_financial_rows(months=6):
    rows = []
    today = business_today()
    first_current = today.replace(day=1)
    conn = get_db_connection()
    if not conn:
        return rows
    try:
        previous_revenue = Decimal("0")
        month_starts = []
        current = first_current
        for _ in range(months):
            month_starts.append(current)
            current = (current - datetime.timedelta(days=1)).replace(day=1)
        for month_start in reversed(month_starts):
            next_month = (month_start.replace(day=28) + datetime.timedelta(days=4)).replace(day=1)
            month_end = next_month - datetime.timedelta(days=1)
            receita = revenue_for_period(conn, month_start, month_end)
            gastos = expenses_for_period(conn, month_start, month_end)
            lucro = receita - gastos
            rows.append({
                "mes": month_start.strftime("%m/%Y"),
                "receita": receita,
                "gastos": gastos,
                "lucro": lucro,
                "clientes_ativos": clients_created_between(conn, month_start, month_end),
                "crescimento": calculate_growth(receita, previous_revenue),
            })
            previous_revenue = receita
    finally:
        conn.close()
    return rows


def get_expenses_by_category(start, end):
    conn = get_db_connection()
    if not conn:
        return []
    try:
        if not table_exists(conn, "gastos_servidor"):
            return []
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT COALESCE(categoria, 'Outros') AS categoria, COALESCE(SUM(valor), 0) AS total
                FROM gastos_servidor
                WHERE data_gasto BETWEEN %s AND %s
                GROUP BY COALESCE(categoria, 'Outros')
                ORDER BY total DESC
                """,
                (start, end),
            )
            return cursor.fetchall()
    finally:
        conn.close()


def calculate_dir_size(path):
    total = 0
    root = Path(path)
    if not root.exists():
        return total
    for item in root.rglob("*"):
        if item.is_file():
            total += item.stat().st_size
    return total


def export_table_to_json(conn, table_name, output_path):
    columns = get_table_columns(conn, table_name)
    if not columns:
        return 0
    order_sql = sql.SQL(" ORDER BY id") if "id" in columns else sql.SQL("")
    query = sql.SQL("SELECT * FROM {}{}").format(sql.Identifier(table_name), order_sql)
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(query)
        rows = cursor.fetchall()
    payload = {
        "table": table_name,
        "columns": columns,
        "rows": rows,
        "exported_at": datetime.datetime.utcnow().isoformat() + "Z",
    }
    output = Path(output_path)
    output.parent.mkdir(parents=True, exist_ok=True)
    with open(output, "w", encoding="utf-8") as file_obj:
        json.dump(payload, file_obj, ensure_ascii=False, indent=2, default=json_default)
    return len(rows)


def import_table_from_json(conn, table_name, input_path):
    with open(input_path, "r", encoding="utf-8") as file_obj:
        payload = json.load(file_obj)
    rows = payload.get("rows", payload if isinstance(payload, list) else [])
    if not rows:
        return 0

    existing_columns = set(get_table_columns(conn, table_name))
    imported = 0
    with conn.cursor() as cursor:
        for row in rows:
            columns = [column for column in row.keys() if column in existing_columns]
            if not columns:
                continue
            values = [Json(row[column]) if isinstance(row[column], (dict, list)) else row[column] for column in columns]
            placeholders = sql.SQL(", ").join(sql.Placeholder() for _ in columns)
            query = sql.SQL("INSERT INTO {} ({}) VALUES ({})").format(
                sql.Identifier(table_name),
                sql.SQL(", ").join(sql.Identifier(column) for column in columns),
                placeholders,
            )
            cursor.execute(query, values)
            imported += 1

        if "id" in existing_columns:
            cursor.execute("SELECT pg_get_serial_sequence(%s, 'id')", (f"public.{table_name}",))
            sequence_name = cursor.fetchone()[0]
            if sequence_name:
                cursor.execute(sql.SQL("SELECT COUNT(*), COALESCE(MAX(id), 0) FROM {}").format(sql.Identifier(table_name)))
                count, max_id = cursor.fetchone()
                if count:
                    cursor.execute("SELECT setval(%s, %s, true)", (sequence_name, max_id))
                else:
                    cursor.execute("SELECT setval(%s, 1, false)", (sequence_name,))
    return imported


def copy_contract_files_to_backup(backup_root):
    data_dir = ensure_storage_dirs()
    source = data_dir / "contracts"
    destination = Path(backup_root) / "contracts"
    if source.exists():
        shutil.copytree(source, destination, dirs_exist_ok=True)
    else:
        destination.mkdir(parents=True, exist_ok=True)
    return calculate_dir_size(destination)


def copy_catalog_files_to_backup(backup_root):
    data_dir = ensure_storage_dirs()
    source = data_dir / "catalogos"
    destination = Path(backup_root) / "catalogos"
    if source.exists():
        shutil.copytree(source, destination, dirs_exist_ok=True)
    else:
        destination.mkdir(parents=True, exist_ok=True)
    return calculate_dir_size(destination)


def restore_contract_files_from_backup(restore_root):
    data_dir = ensure_storage_dirs()
    source = Path(restore_root) / "contracts"
    if not source.exists():
        return 0
    restored = 0
    for folder_name in ["pdf", "signatures"]:
        source_folder = source / folder_name
        destination_folder = data_dir / "contracts" / folder_name
        destination_folder.mkdir(parents=True, exist_ok=True)
        if source_folder.exists():
            for file_path in source_folder.rglob("*"):
                if file_path.is_file():
                    relative = file_path.relative_to(source_folder)
                    target = destination_folder / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(file_path, target)
                    restored += 1
    return restored


def restore_catalog_files_from_backup(restore_root):
    data_dir = ensure_storage_dirs()
    source = Path(restore_root) / "catalogos"
    if not source.exists():
        return 0
    destination = data_dir / "catalogos"
    destination.mkdir(parents=True, exist_ok=True)
    restored = 0
    for file_path in source.rglob("*"):
        if file_path.is_file():
            relative = file_path.relative_to(source)
            target = destination / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(file_path, target)
            restored += 1
    return restored


def create_backup_info(conn, exported_tables, staging_root, zip_name):
    summary = get_financial_summary()
    table_counts = {}
    for table_name in exported_tables:
        try:
            table_counts[table_name] = count_table(conn, table_name)
        except Exception:
            table_counts[table_name] = 0
    return {
        "nome_sistema": "GestUpSystem servidor",
        "backup_version": "1.0",
        "criado_em": datetime.datetime.utcnow().isoformat() + "Z",
        "app_fly": os.environ.get("FLY_APP_NAME", "gestupsystemapi"),
        "nome_arquivo": zip_name,
        "quantidade_clientes": table_counts.get("clientes", 0),
        "quantidade_licencas": table_counts.get("licencas", 0),
        "quantidade_contratos": table_counts.get("contratos_digitais", 0),
        "quantidade_notificacoes": table_counts.get("tabela_notificacoes", 0),
        "quantidade_gastos": table_counts.get("gastos_servidor", 0),
        "quantidade_pagamentos": table_counts.get("pagamentos_servidor", 0),
        "quantidade_trials_leads": table_counts.get("trials_leads", 0),
        "quantidade_catalogos": table_counts.get("catalogos", 0),
        "quantidade_catalogo_veiculos": table_counts.get("catalogo_veiculos", 0),
        "quantidade_anuncios": table_counts.get("anuncios_remotos", 0),
        "quantidade_anuncio_assets": table_counts.get("anuncio_assets", 0),
        "quantidade_anuncio_eventos": table_counts.get("anuncio_eventos", 0),
        "receita_estimada": float(summary.get("receita_mes_atual", 0)),
        "receita_adicional_vitrines": float(summary.get("catalogos", {}).get("receita_adicional_estimada", 0)),
        "gastos_totais_periodo": float(summary.get("gastos_mes_atual", 0)),
        "tamanho_total": calculate_dir_size(staging_root),
        "sha256_zip": None,
        "observacao_sha256": "O hash final do ZIP e registrado em backups_servidor apos a criacao do arquivo.",
        "tabelas_exportadas": exported_tables,
        "contagem_tabelas": table_counts,
    }


def write_pg_dump(output_path):
    pg_dump = shutil.which("pg_dump")
    output = Path(output_path)
    if not pg_dump or not DATABASE_URL:
        output.write_text("-- pg_dump nao disponivel neste ambiente.\n", encoding="utf-8")
        return False
    try:
        subprocess.run(
            [pg_dump, f"--dbname={DATABASE_URL}", f"--file={str(output)}"],
            check=True,
            timeout=90,
            capture_output=True,
            text=True,
        )
        return True
    except Exception as exc:
        output.write_text(f"-- Falha ao executar pg_dump: {exc}\n", encoding="utf-8")
        return False


def zip_directory(source_dir, zip_path):
    source = Path(source_dir)
    zip_path = Path(zip_path)
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for file_path in source.rglob("*"):
            if file_path.is_file():
                archive.write(file_path, file_path.relative_to(source))
    return zip_path


def register_backup_record(zip_path, tipo="manual", status="criado", criado_por="admin", observacoes=None):
    conn = get_db_connection()
    if not conn:
        return None
    try:
        sha256 = file_sha256(zip_path) if Path(zip_path).exists() else None
        tamanho = Path(zip_path).stat().st_size if Path(zip_path).exists() else 0
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO backups_servidor
                    (nome_arquivo, caminho_arquivo, tamanho_bytes, sha256, tipo, status, criado_por, observacoes)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING id
                """,
                (Path(zip_path).name, str(zip_path), tamanho, sha256, tipo, status, criado_por, observacoes),
            )
            backup_id = cursor.fetchone()[0]
        log_server_event(
            "backup_criado",
            "backups_servidor",
            backup_id,
            f"Backup {tipo} criado",
            {"arquivo": str(zip_path), "sha256": sha256},
            conn=conn,
        )
        conn.commit()
        return backup_id
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def create_full_server_backup(tipo="manual", criado_por="admin"):
    data_dir = ensure_storage_dirs()
    timestamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    zip_name = f"{tipo}_gestupsystem_backup_{timestamp}_{uuid.uuid4().hex[:8]}.zip"
    staging_root = data_dir / "tmp" / f"backup_{uuid.uuid4().hex}"
    zip_path = data_dir / "backups" / zip_name
    conn = get_db_connection()
    if not conn:
        raise RuntimeError("Nao foi possivel conectar ao banco para gerar backup.")

    try:
        (staging_root / "database" / "tables").mkdir(parents=True, exist_ok=True)
        (staging_root / "metadata").mkdir(parents=True, exist_ok=True)
        exported_tables = []
        table_counts = {}
        for table_name in list_public_tables(conn):
            try:
                count = export_table_to_json(conn, table_name, staging_root / "database" / "tables" / f"{table_name}.json")
                exported_tables.append(table_name)
                table_counts[table_name] = count
            except Exception as exc:
                print(f"Falha ao exportar tabela {table_name}: {exc}")

        write_pg_dump(staging_root / "database" / "dump.sql")
        copy_contract_files_to_backup(staging_root)
        copy_catalog_files_to_backup(staging_root)
        copy_anuncio_files_to_backup(staging_root)

        env_sample = {
            "SECRET_KEY": "trocar_por_uma_chave_grande",
            "ADMIN_PASSWORD": "sua_senha_admin_forte",
            "API_SECRET_KEY": "mesma_chave_usada_no_app_desktop",
            "DATA_DIR": "/data",
            "DATABASE_URL": "mantido_como_secret_no_fly",
        }
        with open(staging_root / "metadata" / "env_sample.json", "w", encoding="utf-8") as file_obj:
            json.dump(env_sample, file_obj, ensure_ascii=False, indent=2)

        backup_info = create_backup_info(conn, exported_tables, staging_root, zip_name)
        backup_info["contagem_exportada"] = table_counts
        with open(staging_root / "backup_info.json", "w", encoding="utf-8") as file_obj:
            json.dump(backup_info, file_obj, ensure_ascii=False, indent=2, default=json_default)

        zip_directory(staging_root, zip_path)
        backup_id = register_backup_record(zip_path, tipo=tipo, status="criado", criado_por=criado_por)
        return {
            "id": backup_id,
            "path": zip_path,
            "name": zip_name,
            "sha256": file_sha256(zip_path),
            "size": zip_path.stat().st_size,
            "tables": exported_tables,
        }
    finally:
        conn.close()
        shutil.rmtree(staging_root, ignore_errors=True)


def safe_extract_zip(zip_path, destination):
    destination = Path(destination)
    with zipfile.ZipFile(zip_path, "r") as archive:
        for member in archive.infolist():
            target_path = destination / member.filename
            if not is_safe_child_path(destination, target_path):
                raise ValueError("Backup contem caminho inseguro.")
        archive.extractall(destination)


def restore_full_server_backup(zip_path):
    data_dir = ensure_storage_dirs()
    pre_restore = create_full_server_backup(tipo="pre_restore", criado_por="admin")
    restore_root = data_dir / "tmp" / f"restore_{uuid.uuid4().hex}"
    restore_root.mkdir(parents=True, exist_ok=True)
    report = {
        "pre_restore_backup": pre_restore,
        "tabelas_restauradas": {},
        "arquivos_restaurados": 0,
        "avisos": [],
    }

    try:
        safe_extract_zip(zip_path, restore_root)
        info_path = restore_root / "backup_info.json"
        if not info_path.exists():
            raise ValueError("Backup invalido: backup_info.json ausente.")
        with open(info_path, "r", encoding="utf-8") as file_obj:
            backup_info = json.load(file_obj)
        if backup_info.get("nome_sistema") != "GestUpSystem servidor":
            raise ValueError("Backup invalido: sistema de origem nao reconhecido.")

        tables_dir = restore_root / "database" / "tables"
        table_files = {path.stem: path for path in tables_dir.glob("*.json")} if tables_dir.exists() else {}
        conn = get_db_connection()
        if not conn:
            raise RuntimeError("Nao foi possivel conectar ao banco para restaurar.")

        try:
            existing_tables = [table for table in table_files.keys() if table_exists(conn, table)]
            missing_tables = sorted(set(table_files.keys()) - set(existing_tables))
            for table_name in missing_tables:
                report["avisos"].append(f"Tabela ausente ignorada: {table_name}")

            if existing_tables:
                with conn.cursor() as cursor:
                    truncate_query = sql.SQL("TRUNCATE {} RESTART IDENTITY CASCADE").format(
                        sql.SQL(", ").join(sql.Identifier(table_name) for table_name in existing_tables)
                    )
                    cursor.execute(truncate_query)

            priority = [
                "clientes",
                "licencas",
                "trials",
                "lojas_sistema",
                "trials_leads",
                "tabela_notificacoes",
                "contratos_digitais",
                "catalogos",
                "catalogo_modelos",
                "catalogo_veiculos",
                "catalogo_fotos",
                "catalogo_estatisticas",
                "catalogo_pagamentos",
                "anuncios_remotos",
                "anuncio_assets",
                "anuncio_eventos",
                "gastos_servidor",
                "pagamentos_servidor",
                "eventos_servidor",
                "backups_servidor",
            ]
            ordered_tables = [table for table in priority if table in existing_tables]
            ordered_tables += sorted(table for table in existing_tables if table not in ordered_tables)

            for table_name in ordered_tables:
                imported = import_table_from_json(conn, table_name, table_files[table_name])
                report["tabelas_restauradas"][table_name] = imported

            log_server_event(
                "backup_restaurado",
                "backup",
                None,
                "Backup restaurado com sucesso",
                {"arquivo": str(zip_path), "pre_restore": str(pre_restore.get("path"))},
                conn=conn,
            )
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

        report["arquivos_restaurados"] = restore_contract_files_from_backup(restore_root)
        report["arquivos_restaurados"] += restore_catalog_files_from_backup(restore_root)
        report["arquivos_restaurados"] += restore_anuncio_files_from_backup(restore_root)
        register_backup_record(
            pre_restore["path"],
            tipo="pre_restore",
            status="criado",
            criado_por="admin",
            observacoes="Backup automatico criado antes da restauracao.",
        )
        return report
    finally:
        shutil.rmtree(restore_root, ignore_errors=True)


def setup_database():
    print("A executar setup_database()...")
    conn = get_db_connection()
    if not conn:
        print("Setup do banco falhou: conexão não estabelecida.")
        return False
    try:
        with conn.cursor() as cursor:
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS clientes (
                    id SERIAL PRIMARY KEY,
                    nome VARCHAR(255) NOT NULL,
                    tipo_documento VARCHAR(10) NOT NULL,
                    documento VARCHAR(20) UNIQUE NOT NULL,
                    email VARCHAR(255),
                    telefone VARCHAR(20),
                    data_criacao DATE NOT NULL DEFAULT CURRENT_DATE
                );
            """)
            
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS licencas (
                    id SERIAL PRIMARY KEY,
                    cliente_id INTEGER NOT NULL,
                    chave_licenca TEXT UNIQUE NOT NULL,
                    hardware_id TEXT,
                    data_criacao DATE NOT NULL DEFAULT CURRENT_DATE,
                    data_expiracao DATE, 
                    plano VARCHAR(20) NOT NULL, 
                    status TEXT NOT NULL DEFAULT 'DISPONIVEL', 
                    FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE CASCADE
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS tabela_notificacoes (
                    id SERIAL PRIMARY KEY,
                    mensagem TEXT NOT NULL,
                    data_criacao TIMESTAMP NOT NULL DEFAULT NOW(),
                    lida BOOLEAN NOT NULL DEFAULT FALSE,
                    licenca_id INTEGER REFERENCES licencas(id) ON DELETE CASCADE,
                    cliente_id INTEGER REFERENCES clientes(id) ON DELETE CASCADE
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS trials (
                    id SERIAL PRIMARY KEY,
                    hwid TEXT UNIQUE NOT NULL,
                    data_inicio DATE NOT NULL DEFAULT CURRENT_DATE,
                    ip_origem VARCHAR(45)
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS lojas_sistema (
                    id SERIAL PRIMARY KEY,
                    store_uuid UUID UNIQUE NOT NULL,
                    nome_loja TEXT,
                    razao_social TEXT,
                    documento TEXT,
                    responsavel TEXT,
                    email TEXT,
                    whatsapp TEXT,
                    endereco TEXT,
                    cidade TEXT,
                    estado TEXT,
                    app_version TEXT,
                    hardware_id TEXT,
                    chave_licenca TEXT,
                    database_mode TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS trials_leads (
                    id SERIAL PRIMARY KEY,
                    nome_loja TEXT,
                    razao_social TEXT,
                    documento TEXT,
                    responsavel TEXT,
                    telefone TEXT,
                    whatsapp TEXT,
                    email TEXT,
                    endereco TEXT,
                    cidade TEXT,
                    estado TEXT,
                    cep TEXT,
                    app_version TEXT,
                    contract_version TEXT,
                    aceite_contrato BOOLEAN DEFAULT FALSE,
                    contrato_id INTEGER,
                    contrato_hash TEXT,
                    hardware_id TEXT,
                    chave_licenca TEXT,
                    dispositivo_nome TEXT,
                    usuario_windows TEXT,
                    ip_local TEXT,
                    ip_publico TEXT,
                    origem TEXT DEFAULT 'desktop_primeira_instalacao',
                    status TEXT DEFAULT 'novo',
                    observacoes TEXT,
                    primeiro_envio_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    ultimo_envio_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    convertido_cliente_id INTEGER REFERENCES clientes(id) ON DELETE SET NULL
                    ,store_uuid UUID
                    ,fly_store_id INTEGER REFERENCES lojas_sistema(id) ON DELETE SET NULL
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS contratos_digitais (
                    id SERIAL PRIMARY KEY,
                    cliente_id INTEGER REFERENCES clientes(id) ON DELETE SET NULL,
                    licenca_id INTEGER REFERENCES licencas(id) ON DELETE SET NULL,
                    loja_nome TEXT,
                    loja_documento TEXT,
                    loja_responsavel TEXT,
                    loja_telefone TEXT,
                    loja_email TEXT,
                    loja_endereco TEXT,
                    app_version TEXT,
                    contract_version TEXT,
                    aceite_data_hora TIMESTAMP,
                    contrato_hash TEXT,
                    assinatura_hash TEXT,
                    pdf_path TEXT,
                    assinatura_path TEXT,
                    dispositivo_nome TEXT,
                    usuario_windows TEXT,
                    ip_local TEXT,
                    ip_publico TEXT,
                    hardware_id TEXT,
                    chave_licenca TEXT,
                    payload_json JSONB,
                    data_recebimento TIMESTAMP NOT NULL DEFAULT NOW(),
                    observacoes TEXT
                    ,store_uuid UUID
                    ,fly_store_id INTEGER REFERENCES lojas_sistema(id) ON DELETE SET NULL
                    ,texto_aceito_hash TEXT
                    ,confirmacoes_json JSONB
                    ,autorizacao_divulgacao BOOLEAN DEFAULT FALSE
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS eventos_servidor (
                    id SERIAL PRIMARY KEY,
                    tipo TEXT NOT NULL,
                    entidade TEXT,
                    entidade_id INTEGER,
                    mensagem TEXT,
                    payload_json JSONB,
                    data_criacao TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS backups_servidor (
                    id SERIAL PRIMARY KEY,
                    nome_arquivo TEXT NOT NULL,
                    caminho_arquivo TEXT NOT NULL,
                    tamanho_bytes BIGINT,
                    sha256 TEXT,
                    tipo TEXT NOT NULL DEFAULT 'manual',
                    status TEXT NOT NULL DEFAULT 'criado',
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    criado_por TEXT,
                    observacoes TEXT
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS anuncios_remotos (
                    id SERIAL PRIMARY KEY,
                    titulo TEXT NOT NULL,
                    slug TEXT UNIQUE,
                    html_content TEXT NOT NULL,
                    status TEXT DEFAULT 'rascunho',
                    prioridade INTEGER DEFAULT 0,
                    data_inicio TIMESTAMP,
                    data_fim TIMESTAMP,
                    fechar_apos_segundos INTEGER DEFAULT 5,
                    largura INTEGER DEFAULT 760,
                    altura INTEGER DEFAULT 560,
                    sempre_no_topo BOOLEAN DEFAULT TRUE,
                    exibir_uma_vez_por_instalacao BOOLEAN DEFAULT FALSE,
                    exibir_uma_vez_por_versao BOOLEAN DEFAULT FALSE,
                    target_tipo TEXT DEFAULT 'todos',
                    target_valor TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP,
                    criado_por TEXT,
                    observacoes TEXT
                );
            """)

            cursor.execute("""
                ALTER TABLE anuncios_remotos
                ALTER COLUMN exibir_uma_vez_por_instalacao SET DEFAULT FALSE;
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS anuncio_assets (
                    id SERIAL PRIMARY KEY,
                    anuncio_id INTEGER REFERENCES anuncios_remotos(id) ON DELETE CASCADE,
                    filename TEXT NOT NULL,
                    original_filename TEXT,
                    mime_type TEXT,
                    file_path TEXT NOT NULL,
                    tamanho_bytes BIGINT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS anuncio_eventos (
                    id SERIAL PRIMARY KEY,
                    anuncio_id INTEGER REFERENCES anuncios_remotos(id) ON DELETE CASCADE,
                    tipo_evento TEXT NOT NULL,
                    chave_licenca TEXT,
                    hardware_id TEXT,
                    documento_loja TEXT,
                    app_version TEXT,
                    ip TEXT,
                    user_agent TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS gastos_servidor (
                    id SERIAL PRIMARY KEY,
                    descricao TEXT NOT NULL,
                    categoria TEXT,
                    valor NUMERIC(12,2) NOT NULL DEFAULT 0,
                    data_gasto DATE NOT NULL DEFAULT CURRENT_DATE,
                    recorrente BOOLEAN DEFAULT FALSE,
                    frequencia TEXT,
                    observacoes TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS pagamentos_servidor (
                    id SERIAL PRIMARY KEY,
                    cliente_id INTEGER REFERENCES clientes(id) ON DELETE SET NULL,
                    licenca_id INTEGER REFERENCES licencas(id) ON DELETE SET NULL,
                    descricao TEXT,
                    valor NUMERIC(12,2) NOT NULL DEFAULT 0,
                    data_pagamento DATE NOT NULL DEFAULT CURRENT_DATE,
                    metodo TEXT,
                    status TEXT DEFAULT 'pago',
                    referencia_externa TEXT,
                    observacoes TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogos (
                    id SERIAL PRIMARY KEY,
                    cliente_id INTEGER REFERENCES clientes(id) ON DELETE CASCADE,
                    licenca_id INTEGER REFERENCES licencas(id) ON DELETE SET NULL,
                    slug TEXT UNIQUE NOT NULL,
                    nome_loja TEXT NOT NULL,
                    logo_path TEXT,
                    telefone_whatsapp TEXT,
                    cidade TEXT,
                    estado TEXT,
                    endereco TEXT,
                    descricao TEXT,
                    plano TEXT NOT NULL DEFAULT 'FREE',
                    status_pagamento TEXT NOT NULL DEFAULT 'ativo',
                    catalogo_online BOOLEAN DEFAULT TRUE,
                    modelo_catalogo INTEGER DEFAULT 1,
                    cor_primaria TEXT DEFAULT '#0d6efd',
                    cor_secundaria TEXT DEFAULT '#212529',
                    mostrar_financiamento BOOLEAN DEFAULT TRUE,
                    mostrar_km BOOLEAN DEFAULT TRUE,
                    mostrar_cor BOOLEAN DEFAULT TRUE,
                    mostrar_preco BOOLEAN DEFAULT TRUE,
                    mostrar_botao_whatsapp BOOLEAN DEFAULT TRUE,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogo_veiculos (
                    id SERIAL PRIMARY KEY,
                    catalogo_id INTEGER REFERENCES catalogos(id) ON DELETE CASCADE,
                    veiculo_local_id TEXT,
                    titulo TEXT NOT NULL,
                    marca TEXT,
                    modelo TEXT,
                    ano TEXT,
                    ano_modelo TEXT,
                    cor TEXT,
                    km TEXT,
                    combustivel TEXT,
                    cambio TEXT,
                    placa_parcial TEXT,
                    preco NUMERIC(12,2),
                    preco_texto TEXT,
                    aceita_financiamento BOOLEAN DEFAULT FALSE,
                    descricao TEXT,
                    observacoes TEXT,
                    status TEXT NOT NULL DEFAULT 'disponivel',
                    destaque BOOLEAN DEFAULT FALSE,
                    ordem INTEGER DEFAULT 0,
                    publicado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    atualizado_em TIMESTAMP,
                    vendido_em TIMESTAMP
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogo_fotos (
                    id SERIAL PRIMARY KEY,
                    veiculo_id INTEGER REFERENCES catalogo_veiculos(id) ON DELETE CASCADE,
                    caminho_arquivo TEXT NOT NULL,
                    caminho_thumb TEXT,
                    ordem INTEGER DEFAULT 0,
                    tamanho_bytes BIGINT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogo_estatisticas (
                    id SERIAL PRIMARY KEY,
                    catalogo_id INTEGER REFERENCES catalogos(id) ON DELETE CASCADE,
                    veiculo_id INTEGER REFERENCES catalogo_veiculos(id) ON DELETE SET NULL,
                    tipo_evento TEXT NOT NULL,
                    ip TEXT,
                    user_agent TEXT,
                    origem TEXT,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogo_pagamentos (
                    id SERIAL PRIMARY KEY,
                    catalogo_id INTEGER REFERENCES catalogos(id) ON DELETE CASCADE,
                    licenca_id INTEGER REFERENCES licencas(id) ON DELETE SET NULL,
                    plano TEXT NOT NULL,
                    valor_adicional NUMERIC(12,2) DEFAULT 0,
                    status TEXT NOT NULL DEFAULT 'pendente',
                    referencia_externa TEXT,
                    vencimento DATE,
                    pago_em TIMESTAMP,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW(),
                    observacoes TEXT
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS catalogo_modelos (
                    id SERIAL PRIMARY KEY,
                    nome TEXT NOT NULL,
                    descricao TEXT,
                    ativo BOOLEAN DEFAULT TRUE,
                    criado_em TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS produtos (
                    id SERIAL PRIMARY KEY,
                    product_key TEXT UNIQUE NOT NULL,
                    nome TEXT NOT NULL,
                    ativo BOOLEAN NOT NULL DEFAULT TRUE,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS usuarios (
                    id SERIAL PRIMARY KEY,
                    name TEXT NOT NULL,
                    email TEXT UNIQUE NOT NULL,
                    phone TEXT,
                    password_hash TEXT NOT NULL,
                    email_verified BOOLEAN NOT NULL DEFAULT FALSE,
                    ativo BOOLEAN NOT NULL DEFAULT TRUE,
                    failed_login_attempts INTEGER NOT NULL DEFAULT 0,
                    locked_until TIMESTAMP,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    updated_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    ultimo_login TIMESTAMP
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS assinaturas (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    product_key TEXT NOT NULL REFERENCES produtos(product_key),
                    plano TEXT NOT NULL DEFAULT 'free',
                    status TEXT NOT NULL DEFAULT 'trial',
                    data_inicio TIMESTAMP NOT NULL DEFAULT NOW(),
                    data_fim TIMESTAMP,
                    origem_pagamento TEXT,
                    mercado_pago_subscription_id TEXT,
                    mercado_pago_customer_id TEXT,
                    trial_ativo BOOLEAN NOT NULL DEFAULT TRUE,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS usuario_produtos (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    product_key TEXT NOT NULL REFERENCES produtos(product_key),
                    papel TEXT NOT NULL DEFAULT 'user',
                    ativo BOOLEAN NOT NULL DEFAULT TRUE,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    UNIQUE (usuario_id, product_key)
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS refresh_tokens (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    product_key TEXT NOT NULL REFERENCES produtos(product_key),
                    token_hash TEXT UNIQUE NOT NULL,
                    expires_at TIMESTAMP NOT NULL,
                    revoked_at TIMESTAMP,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    user_agent TEXT,
                    ip_address TEXT
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS password_reset_tokens (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    token_hash TEXT UNIQUE NOT NULL,
                    expires_at TIMESTAMP NOT NULL,
                    used_at TIMESTAMP,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS prestador_backups (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    product_key TEXT NOT NULL DEFAULT 'prestador' REFERENCES produtos(product_key),
                    filename TEXT NOT NULL,
                    storage_path TEXT NOT NULL,
                    tamanho_bytes BIGINT NOT NULL DEFAULT 0,
                    checksum TEXT NOT NULL,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute("""
                CREATE TABLE IF NOT EXISTS prestador_sync (
                    id SERIAL PRIMARY KEY,
                    usuario_id INTEGER NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
                    product_key TEXT NOT NULL DEFAULT 'prestador' REFERENCES produtos(product_key),
                    device_id TEXT,
                    app_version TEXT,
                    last_sync_at TIMESTAMP NOT NULL DEFAULT NOW(),
                    payload_resumo JSONB,
                    created_at TIMESTAMP NOT NULL DEFAULT NOW()
                );
            """)

            cursor.execute(
                """
                INSERT INTO produtos (product_key, nome, ativo)
                VALUES
                    ('vehicles', 'GestUpSystem Veiculos', TRUE),
                    ('prestador', 'GestUpSystem Prestador', TRUE)
                ON CONFLICT (product_key)
                DO UPDATE SET nome = EXCLUDED.nome
                """
            )

            indices = [
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_loja_documento ON contratos_digitais(loja_documento)",
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_chave_licenca ON contratos_digitais(chave_licenca)",
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_contract_version ON contratos_digitais(contract_version)",
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_data_recebimento ON contratos_digitais(data_recebimento)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_documento ON trials_leads(documento)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_hardware_id ON trials_leads(hardware_id)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_whatsapp ON trials_leads(whatsapp)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_status ON trials_leads(status)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_primeiro_envio_em ON trials_leads(primeiro_envio_em)",
                "CREATE INDEX IF NOT EXISTS idx_lojas_sistema_documento ON lojas_sistema(documento)",
                "CREATE INDEX IF NOT EXISTS idx_lojas_sistema_email ON lojas_sistema(email)",
                "CREATE INDEX IF NOT EXISTS idx_backups_servidor_criado_em ON backups_servidor(criado_em)",
                "CREATE INDEX IF NOT EXISTS idx_anuncios_remotos_status ON anuncios_remotos(status)",
                "CREATE INDEX IF NOT EXISTS idx_anuncios_remotos_data_inicio ON anuncios_remotos(data_inicio)",
                "CREATE INDEX IF NOT EXISTS idx_anuncios_remotos_data_fim ON anuncios_remotos(data_fim)",
                "CREATE INDEX IF NOT EXISTS idx_anuncios_remotos_prioridade ON anuncios_remotos(prioridade)",
                "CREATE INDEX IF NOT EXISTS idx_anuncio_eventos_anuncio_id ON anuncio_eventos(anuncio_id)",
                "CREATE INDEX IF NOT EXISTS idx_anuncio_eventos_tipo_evento ON anuncio_eventos(tipo_evento)",
                "CREATE INDEX IF NOT EXISTS idx_anuncio_eventos_hardware_id ON anuncio_eventos(hardware_id)",
                "CREATE INDEX IF NOT EXISTS idx_anuncio_eventos_chave_licenca ON anuncio_eventos(chave_licenca)",
                "CREATE INDEX IF NOT EXISTS idx_gastos_servidor_data_gasto ON gastos_servidor(data_gasto)",
                "CREATE INDEX IF NOT EXISTS idx_pagamentos_servidor_data_pagamento ON pagamentos_servidor(data_pagamento)",
                "CREATE INDEX IF NOT EXISTS idx_pagamentos_servidor_cliente_id ON pagamentos_servidor(cliente_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogos_slug ON catalogos(slug)",
                "CREATE INDEX IF NOT EXISTS idx_catalogos_cliente_id ON catalogos(cliente_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogos_licenca_id ON catalogos(licenca_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogos_status_pagamento ON catalogos(status_pagamento)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_veiculos_catalogo_id ON catalogo_veiculos(catalogo_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_veiculos_status ON catalogo_veiculos(status)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_veiculos_local ON catalogo_veiculos(catalogo_id, veiculo_local_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_estatisticas_catalogo_id ON catalogo_estatisticas(catalogo_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_estatisticas_veiculo_id ON catalogo_estatisticas(veiculo_id)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_estatisticas_tipo_evento ON catalogo_estatisticas(tipo_evento)",
                "CREATE INDEX IF NOT EXISTS idx_catalogo_estatisticas_criado_em ON catalogo_estatisticas(criado_em)",
                "CREATE UNIQUE INDEX IF NOT EXISTS idx_usuarios_email_lower ON usuarios(LOWER(email))",
                "CREATE INDEX IF NOT EXISTS idx_assinaturas_usuario_produto ON assinaturas(usuario_id, product_key)",
                "CREATE INDEX IF NOT EXISTS idx_assinaturas_status ON assinaturas(product_key, status)",
                "CREATE INDEX IF NOT EXISTS idx_refresh_tokens_usuario ON refresh_tokens(usuario_id, product_key)",
                "CREATE INDEX IF NOT EXISTS idx_refresh_tokens_expires ON refresh_tokens(expires_at)",
                "CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_expires ON password_reset_tokens(expires_at)",
                "CREATE INDEX IF NOT EXISTS idx_prestador_backups_usuario ON prestador_backups(usuario_id, created_at)",
                "CREATE INDEX IF NOT EXISTS idx_prestador_sync_usuario ON prestador_sync(usuario_id, last_sync_at)",
            ]
            for indice in indices:
                cursor.execute(indice)
            cursor.execute(
                """
                INSERT INTO catalogo_modelos (id, nome, descricao, ativo)
                VALUES
                    (1, 'Modelo Classico', 'Layout simples e direto.', TRUE),
                    (2, 'Modelo Moderno', 'Layout visual para catalogos com fotos.', TRUE),
                    (3, 'Grade Compacta', 'Lista densa para estoque maior.', TRUE),
                    (4, 'Destaques', 'Prioriza veiculos destacados.', TRUE),
                    (5, 'Minimalista', 'Visual limpo e objetivo.', TRUE),
                    (6, 'Comercial', 'Foco em chamada para WhatsApp.', TRUE)
                ON CONFLICT (id) DO NOTHING
                """
            )
            conn.commit()

            # --- MIGRAÇÕES ---
            
            # 1. Coluna VALOR na tabela LICENCAS
            try:
                cursor.execute("SELECT valor FROM licencas LIMIT 1")
            except psycopg2.Error as e:
                if e.pgcode == '42703':
                    conn.rollback()
                    print("!!! APLICANDO MIGRAÇÃO: Adicionando coluna 'valor' à tabela licencas.")
                    cursor.execute("ALTER TABLE licencas ADD COLUMN valor NUMERIC(10, 2) DEFAULT 0.00")
                    conn.commit()
                else:
                    raise e

            # 2. Notificações
            colunas_vitrine_licenca = [
                ("vitrine_habilitada", "BOOLEAN DEFAULT FALSE"),
                ("vitrine_plano", "TEXT DEFAULT 'NONE'"),
                ("vitrine_valor_adicional", "NUMERIC(12,2) DEFAULT 0"),
                ("vitrine_status", "TEXT DEFAULT 'inativo'"),
                ("vitrine_atualizado_em", "TIMESTAMP"),
            ]
            for coluna, definicao in colunas_vitrine_licenca:
                if not column_exists("licencas", coluna, conn):
                    cursor.execute(f"ALTER TABLE licencas ADD COLUMN {coluna} {definicao}")
                    conn.commit()

            catalog_table_columns = {
                "catalogos": [
                    ("logo_path", "TEXT"),
                    ("mostrar_financiamento", "BOOLEAN DEFAULT TRUE"),
                    ("mostrar_km", "BOOLEAN DEFAULT TRUE"),
                    ("mostrar_cor", "BOOLEAN DEFAULT TRUE"),
                    ("mostrar_preco", "BOOLEAN DEFAULT TRUE"),
                    ("mostrar_botao_whatsapp", "BOOLEAN DEFAULT TRUE"),
                    ("atualizado_em", "TIMESTAMP"),
                ],
                "catalogo_veiculos": [
                    ("placa_parcial", "TEXT"),
                    ("preco_texto", "TEXT"),
                    ("observacoes", "TEXT"),
                    ("destaque", "BOOLEAN DEFAULT FALSE"),
                    ("ordem", "INTEGER DEFAULT 0"),
                    ("atualizado_em", "TIMESTAMP"),
                    ("vendido_em", "TIMESTAMP"),
                ],
                "catalogo_fotos": [
                    ("caminho_thumb", "TEXT"),
                    ("tamanho_bytes", "BIGINT"),
                ],
                "catalogo_pagamentos": [
                    ("referencia_externa", "TEXT"),
                    ("vencimento", "DATE"),
                    ("pago_em", "TIMESTAMP"),
                    ("observacoes", "TEXT"),
                ],
            }
            for tabela, colunas in catalog_table_columns.items():
                for coluna, definicao in colunas:
                    if not column_exists(tabela, coluna, conn):
                        cursor.execute(f"ALTER TABLE {tabela} ADD COLUMN {coluna} {definicao}")
                        conn.commit()

            subscription_columns = [
                ("mercado_pago_plan_code", "TEXT"),
                ("external_reference", "TEXT"),
                ("manage_url", "TEXT"),
                ("last_payment_status", "TEXT"),
            ]
            for coluna, definicao in subscription_columns:
                if not column_exists("assinaturas", coluna, conn):
                    cursor.execute(
                        f"ALTER TABLE assinaturas ADD COLUMN {coluna} {definicao}"
                    )
                    conn.commit()
            cursor.execute(
                "CREATE INDEX IF NOT EXISTS idx_assinaturas_mp_id "
                "ON assinaturas(mercado_pago_subscription_id)"
            )
            cursor.execute(
                "CREATE INDEX IF NOT EXISTS idx_assinaturas_external_reference "
                "ON assinaturas(external_reference)"
            )
            conn.commit()

            trial_lead_columns = [
                ("nome_loja", "TEXT"),
                ("razao_social", "TEXT"),
                ("documento", "TEXT"),
                ("responsavel", "TEXT"),
                ("telefone", "TEXT"),
                ("whatsapp", "TEXT"),
                ("email", "TEXT"),
                ("endereco", "TEXT"),
                ("cidade", "TEXT"),
                ("estado", "TEXT"),
                ("cep", "TEXT"),
                ("app_version", "TEXT"),
                ("contract_version", "TEXT"),
                ("aceite_contrato", "BOOLEAN DEFAULT FALSE"),
                ("contrato_id", "INTEGER"),
                ("contrato_hash", "TEXT"),
                ("hardware_id", "TEXT"),
                ("chave_licenca", "TEXT"),
                ("dispositivo_nome", "TEXT"),
                ("usuario_windows", "TEXT"),
                ("ip_local", "TEXT"),
                ("ip_publico", "TEXT"),
                ("origem", "TEXT DEFAULT 'desktop_primeira_instalacao'"),
                ("status", "TEXT DEFAULT 'novo'"),
                ("observacoes", "TEXT"),
                ("primeiro_envio_em", "TIMESTAMP NOT NULL DEFAULT NOW()"),
                ("ultimo_envio_em", "TIMESTAMP NOT NULL DEFAULT NOW()"),
                ("convertido_cliente_id", "INTEGER REFERENCES clientes(id) ON DELETE SET NULL"),
                ("store_uuid", "UUID"),
                ("fly_store_id", "INTEGER REFERENCES lojas_sistema(id) ON DELETE SET NULL"),
            ]
            for coluna, definicao in trial_lead_columns:
                if not column_exists("trials_leads", coluna, conn):
                    cursor.execute(f"ALTER TABLE trials_leads ADD COLUMN {coluna} {definicao}")
                    conn.commit()

            contract_columns = [
                ("store_uuid", "UUID"),
                ("fly_store_id", "INTEGER REFERENCES lojas_sistema(id) ON DELETE SET NULL"),
                ("texto_aceito_hash", "TEXT"),
                ("confirmacoes_json", "JSONB"),
                ("autorizacao_divulgacao", "BOOLEAN DEFAULT FALSE"),
            ]
            for coluna, definicao in contract_columns:
                if not column_exists("contratos_digitais", coluna, conn):
                    cursor.execute(
                        f"ALTER TABLE contratos_digitais ADD COLUMN {coluna} {definicao}"
                    )
                    conn.commit()
            for index_sql in (
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_store_uuid ON trials_leads(store_uuid)",
                "CREATE INDEX IF NOT EXISTS idx_trials_leads_fly_store_id ON trials_leads(fly_store_id)",
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_store_uuid ON contratos_digitais(store_uuid)",
                "CREATE INDEX IF NOT EXISTS idx_contratos_digitais_fly_store_id ON contratos_digitais(fly_store_id)",
            ):
                cursor.execute(index_sql)
            conn.commit()

            colunas_notificacoes = [
                ('licenca_id', 'INTEGER', 'REFERENCES licencas(id) ON DELETE CASCADE'),
                ('cliente_id', 'INTEGER', 'REFERENCES clientes(id) ON DELETE CASCADE')
            ]
            for coluna, tipo, constraint in colunas_notificacoes:
                try:
                    cursor.execute(f"SELECT {coluna} FROM tabela_notificacoes LIMIT 1")
                except psycopg2.Error as e:
                    if e.pgcode == '42703':
                        conn.rollback()
                        cursor.execute(f"ALTER TABLE tabela_notificacoes ADD COLUMN {coluna} {tipo}")
                        if constraint:
                            cursor.execute(f"ALTER TABLE tabela_notificacoes ADD CONSTRAINT fk_{coluna}_on_notificacoes FOREIGN KEY ({coluna}) {constraint}")
                        conn.commit()
                    else:
                        raise e
            
            # 3. Trials
            novas_colunas_trial = [
                ('ip_origem', 'VARCHAR(45)'),
                ('nome', 'VARCHAR(255)'),
                ('email', 'VARCHAR(255)'),
                ('whatsapp', 'VARCHAR(50)')
            ]
            for coluna, tipo in novas_colunas_trial:
                try:
                    cursor.execute(f"SELECT {coluna} FROM trials LIMIT 1")
                except psycopg2.Error as e:
                    if e.pgcode == '42703':
                        conn.rollback()
                        cursor.execute(f"ALTER TABLE trials ADD COLUMN {coluna} {tipo}")
                        conn.commit()
                    else:
                        raise e

            conn.commit()
            print("Banco de dados verificado e atualizado com sucesso.")
            return True

    except Exception as e:
        print(f"Erro ao configurar tabelas: {e}")
        if conn: conn.rollback()
        return False
    finally:
        if conn: conn.close()


def ensure_database_ready(force=False):
    global _DATABASE_SETUP_DONE
    if _DATABASE_SETUP_DONE and not force:
        return True
    try:
        ok = setup_database()
        _DATABASE_SETUP_DONE = bool(ok)
        return bool(ok)
    except Exception as exc:
        app.logger.exception("Falha ao preparar banco de dados")
        print(f"Falha ao preparar banco de dados: {exc}")
        return False


@app.before_request
def ensure_database_before_request():
    endpoint = request.endpoint or ""
    disabled_catalog_endpoints = {
        "catalog_media",
        "api_catalog_config",
        "api_catalog_status",
        "api_catalog_vehicle_upsert",
        "api_catalog_vehicle_remove",
        "api_catalog_vehicle_sold",
        "api_catalog_stats",
        "api_catalog_share_card",
        "public_catalog",
        "public_catalog_vehicle",
        "public_catalog_whatsapp",
        "public_catalog_vehicle_whatsapp",
        "admin_catalogs",
        "admin_catalog_detail",
        "admin_catalog_update_plan",
        "admin_catalog_toggle_online",
        "admin_catalog_payment_status",
        "api_trials_register",
    }
    if endpoint in {"home"} or endpoint in disabled_catalog_endpoints or endpoint == "static":
        return None
    if not ensure_database_ready():
        app.logger.warning("Banco ainda nao preparado; request seguira com tratamento normal.")
    return None

def verificar_expiracoes_e_notificar():
    conn = get_db_connection()
    if not conn: return
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            hoje = business_today()
            data_limite = hoje + datetime.timedelta(days=DIAS_AVISO_VENCIMENTO)
            
            cursor.execute(
                """
                UPDATE licencas
                SET status = 'ATIVA'
                WHERE status = 'EXPIRADA'
                  AND data_expiracao >= %s
                  AND hardware_id IS NOT NULL
                """,
                (hoje,),
            )
            cursor.execute(
                """
                UPDATE licencas
                SET status = 'EXPIRADA'
                WHERE data_expiracao < %s
                  AND status NOT IN ('EXPIRADA', 'INATIVA')
                """,
                (hoje,),
            )
            conn.commit()

            cursor.execute("""
                SELECT l.id, c.nome, l.data_expiracao, l.cliente_id 
                FROM licencas l
                JOIN clientes c ON l.cliente_id = c.id
                WHERE l.status = 'ATIVA' AND l.data_expiracao <= %s AND l.data_expiracao >= %s
            """, (data_limite, hoje))
            licencas_a_vencer = cursor.fetchall()

            for licenca in licencas_a_vencer:
                cursor.execute("SELECT id FROM tabela_notificacoes WHERE licenca_id = %s AND lida = FALSE", (licenca['id'],))
                if not cursor.fetchone():
                    dias_restantes = (licenca['data_expiracao'] - hoje).days
                    mensagem = f"A licença de {licenca['nome']} vence em {dias_restantes} dias."
                    if dias_restantes == 0: mensagem = f"A licença de {licenca['nome']} vence hoje."
                    
                    cursor.execute(
                        "INSERT INTO tabela_notificacoes (licenca_id, mensagem, cliente_id) VALUES (%s, %s, %s)", 
                        (licenca['id'], mensagem, licenca['cliente_id'])
                    )
                    conn.commit()
    except Exception as e:
        print(f"Erro ao verificar expirações: {e}")
    finally:
        if conn: conn.close()

def login_required(view):
    @functools.wraps(view)
    def wrapped_view(**kwargs):
        if 'logged_in' not in session:
            return redirect(url_for('login'))
        return view(**kwargs)
    return wrapped_view


def fetch_api_user(conn, usuario_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT * FROM usuarios WHERE id = %s", (usuario_id,))
        return cursor.fetchone()


def public_user_payload(user):
    return {
        "id": user["id"],
        "name": user.get("name"),
        "email": user.get("email"),
        "phone": user.get("phone"),
    }


def issue_auth_tokens(conn, user, product_key):
    refresh_token = create_refresh_token()
    expires_at = datetime.datetime.utcnow() + datetime.timedelta(days=REFRESH_TOKEN_TTL_DAYS)
    with conn.cursor() as cursor:
        cursor.execute(
            """
            INSERT INTO refresh_tokens
                (usuario_id, product_key, token_hash, expires_at, user_agent, ip_address)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            (
                user["id"],
                product_key,
                token_hash(refresh_token),
                expires_at,
                request.headers.get("User-Agent", ""),
                client_ip_address(),
            ),
        )
    return create_access_token(user["id"], product_key), refresh_token


def effective_subscription(conn, usuario_id, product_key):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            """
            SELECT *
            FROM assinaturas
            WHERE usuario_id = %s AND product_key = %s
            ORDER BY
                CASE status
                    WHEN 'active' THEN 1
                    WHEN 'cancel_at_period_end' THEN 2
                    WHEN 'trial' THEN 3
                    WHEN 'pending' THEN 4
                    WHEN 'blocked' THEN 5
                    WHEN 'canceled' THEN 6
                    ELSE 7
                END,
                created_at DESC,
                id DESC
            LIMIT 1
            """,
            (usuario_id, product_key),
        )
        subscription = cursor.fetchone()

    now = datetime.datetime.now()
    if subscription:
        status = str(subscription.get("status") or "").lower()
        end = subscription.get("data_fim")
        if isinstance(end, datetime.date) and not isinstance(end, datetime.datetime):
            end = datetime.datetime.combine(end, datetime.time.max)
        within_period = not end or end >= now
        if status == "active" and within_period:
            return subscription
        if status == "cancel_at_period_end" and end and within_period:
            return subscription
        if status == "trial" and bool_from_db(subscription.get("trial_ativo")) and within_period:
            return subscription
        if status in {"blocked", "canceled"}:
            return subscription

    return {
        "usuario_id": usuario_id,
        "product_key": product_key,
        "plano": "free",
        "status": "canceled",
        "data_fim": None,
        "trial_ativo": False,
    }


def subscription_api_payload(conn, user, product_key):
    subscription = effective_subscription(conn, user["id"], product_key)
    plan = str(subscription.get("plano") or "free").lower()
    status = str(subscription.get("status") or "trial").lower()
    if status not in {"active", "trial", "cancel_at_period_end"}:
        plan = "free"
    expires_at = subscription.get("data_fim")
    if isinstance(expires_at, (datetime.date, datetime.datetime)):
        expires_at = expires_at.isoformat()
    return {
        "ok": True,
        "user": public_user_payload(user),
        "product": {"key": product_key, "name": PRODUCT_NAMES.get(product_key, product_key)},
        "subscription": {
            "plan": plan,
            "status": status,
            "expires_at": expires_at,
            "trial_active": bool_from_db(subscription.get("trial_ativo")),
            "manage_url": subscription.get("manage_url"),
            "payment_status": subscription.get("last_payment_status"),
        },
        "features": plan_features(product_key, plan),
    }


def mercado_pago_request(method, path, payload=None):
    if not MERCADO_PAGO_ACCESS_TOKEN:
        raise RuntimeError("mercado_pago_not_configured")
    response = requests.request(
        method,
        f"{MERCADO_PAGO_API_BASE}{path}",
        headers={
            "Authorization": f"Bearer {MERCADO_PAGO_ACCESS_TOKEN}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=25,
    )
    try:
        body = response.json()
    except ValueError:
        body = {"message": response.text}
    if response.status_code < 200 or response.status_code >= 300:
        message = body.get("message") if isinstance(body, dict) else None
        raise RuntimeError(message or f"mercado_pago_http_{response.status_code}")
    return body


def mercado_pago_external_reference(usuario_id, product_key, plan_code):
    return f"gestup|{product_key}|{usuario_id}|{plan_code}"


def parse_mercado_pago_external_reference(value):
    parts = str(value or "").split("|")
    if len(parts) != 4 or parts[0] != "gestup":
        return None
    try:
        return {
            "product_key": parts[1],
            "usuario_id": int(parts[2]),
            "plan_code": parts[3],
        }
    except (TypeError, ValueError):
        return None


def parse_iso_datetime(value):
    if not value:
        return None
    try:
        return datetime.datetime.fromisoformat(str(value).replace("Z", "+00:00")).replace(tzinfo=None)
    except ValueError:
        return None


def sync_mercado_pago_subscription(conn, subscription, payment_status=None):
    subscription_id = str(subscription.get("id") or "").strip()
    reference = parse_mercado_pago_external_reference(subscription.get("external_reference"))
    if not subscription_id:
        raise ValueError("missing_subscription_id")

    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "SELECT * FROM assinaturas WHERE mercado_pago_subscription_id = %s ORDER BY id DESC LIMIT 1",
            (subscription_id,),
        )
        current = cursor.fetchone()

        usuario_id = current.get("usuario_id") if current else None
        product_key = current.get("product_key") if current else None
        plan_code = current.get("mercado_pago_plan_code") if current else None
        if reference:
            usuario_id = usuario_id or reference["usuario_id"]
            product_key = product_key or reference["product_key"]
            plan_code = plan_code or reference["plan_code"]
        plan = MERCADO_PAGO_PLANS.get(str(plan_code or ""))
        if not usuario_id or not product_key or not plan:
            raise ValueError("subscription_identity_not_found")

        mp_status = str(subscription.get("status") or "pending").lower()
        status = {
            "authorized": "active",
            "pending": "pending",
            "paused": "blocked",
            "cancelled": "canceled",
            "canceled": "canceled",
        }.get(mp_status, "pending")
        current_status = str(current.get("status") or "").lower() if current else ""
        current_end = current.get("data_fim") if current else None
        if isinstance(current_end, datetime.date) and not isinstance(
            current_end,
            datetime.datetime,
        ):
            current_end = datetime.datetime.combine(current_end, datetime.time.max)
        normalized_payment_status = str(payment_status or "").lower()
        if normalized_payment_status in {
            "rejected",
            "cancelled",
            "canceled",
            "refunded",
        }:
            status = "pending"
        if (
            current_status == "cancel_at_period_end"
            and current_end
            and current_end >= datetime.datetime.now()
        ):
            status = "cancel_at_period_end"
        next_payment = parse_iso_datetime(subscription.get("next_payment_date"))
        if status == "cancel_at_period_end" and current_end:
            next_payment = current_end
        manage_url = subscription.get("init_point")
        payer_id = subscription.get("payer_id")
        external_reference = subscription.get("external_reference")

        if current:
            cursor.execute(
                """
                UPDATE assinaturas
                SET plano=%s, status=%s, data_fim=%s,
                    origem_pagamento='mercado_pago',
                    mercado_pago_customer_id=%s,
                    mercado_pago_plan_code=%s,
                    external_reference=%s,
                    manage_url=COALESCE(%s, manage_url),
                    last_payment_status=COALESCE(%s, last_payment_status),
                    trial_ativo=FALSE, updated_at=NOW()
                WHERE id=%s
                RETURNING *
                """,
                (
                    plan["tier"], status, next_payment, str(payer_id or "") or None,
                    plan_code, external_reference, manage_url, payment_status,
                    current["id"],
                ),
            )
        else:
            cursor.execute(
                """
                INSERT INTO assinaturas
                    (usuario_id, product_key, plano, status, data_fim,
                     origem_pagamento, mercado_pago_subscription_id,
                     mercado_pago_customer_id, mercado_pago_plan_code,
                     external_reference, manage_url, last_payment_status,
                     trial_ativo)
                VALUES (%s,%s,%s,%s,%s,'mercado_pago',%s,%s,%s,%s,%s,%s,FALSE)
                RETURNING *
                """,
                (
                    usuario_id, product_key, plan["tier"], status, next_payment,
                    subscription_id, str(payer_id or "") or None, plan_code,
                    external_reference, manage_url, payment_status,
                ),
            )
        return cursor.fetchone()


def send_password_reset_email(email, reset_token):
    if not SMTP_HOST or not SMTP_FROM_EMAIL:
        return False
    reset_url = f"{PUBLIC_BASE_URL}/auth/reset-password?token={quote_plus(reset_token)}"
    message = EmailMessage()
    message["Subject"] = "Redefinição de senha - GestUpSystem"
    message["From"] = SMTP_FROM_EMAIL
    message["To"] = email
    message.set_content(
        "Recebemos uma solicitação para redefinir sua senha GestUpSystem.\n\n"
        f"Abra este link para criar uma nova senha:\n{reset_url}\n\n"
        f"O link expira em {PASSWORD_RESET_TTL_MINUTES} minutos. "
        "Se você não fez esta solicitação, ignore esta mensagem."
    )
    with smtplib.SMTP(SMTP_HOST, SMTP_PORT, timeout=20) as smtp:
        if SMTP_USE_TLS:
            smtp.starttls()
        if SMTP_USERNAME:
            smtp.login(SMTP_USERNAME, SMTP_PASSWORD)
        smtp.send_message(message)
    return True


def update_password_from_reset_token(reset_token, new_password):
    if not reset_token or len(new_password) < 8:
        return False, "Informe o código e uma senha com pelo menos 8 caracteres."
    conn = get_db_connection()
    if not conn:
        return False, "Banco de dados indisponível."
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT * FROM password_reset_tokens
                WHERE token_hash=%s AND used_at IS NULL AND expires_at > NOW()
                """,
                (token_hash(reset_token),),
            )
            row = cursor.fetchone()
            if not row:
                return False, "Link inválido ou expirado."
            cursor.execute(
                """
                UPDATE usuarios SET password_hash=%s, failed_login_attempts=0,
                    locked_until=NULL, updated_at=NOW() WHERE id=%s
                """,
                (generate_password_hash(new_password), row["usuario_id"]),
            )
            cursor.execute(
                "UPDATE password_reset_tokens SET used_at=NOW() WHERE id=%s",
                (row["id"],),
            )
            cursor.execute(
                "UPDATE refresh_tokens SET revoked_at=NOW() WHERE usuario_id=%s AND revoked_at IS NULL",
                (row["usuario_id"],),
            )
        conn.commit()
        return True, "Senha redefinida. Volte ao aplicativo e entre novamente."
    finally:
        conn.close()


def prestador_backup_dir(usuario_id):
    path = ensure_storage_dirs() / "prestador_backups" / str(usuario_id)
    path.mkdir(parents=True, exist_ok=True)
    return path

# --- ROUTES ---

@app.route('/')
def home():
    return "Servidor de Licenças GESTUPSYSTEM está online!"

@app.route('/api/v1/auth/register', methods=['POST'])
def api_v1_auth_register():
    payload = request.get_json(silent=True) or {}
    product_key = app_id_to_product(payload.get("app_id"))
    if not product_key:
        return jsonify({"ok": False, "error": "invalid_app_id", "message": "app_id invalido."}), 400

    name = str(payload.get("name") or "").strip()
    email = str(payload.get("email") or "").strip().lower()
    phone = str(payload.get("phone") or "").strip() or None
    password = str(payload.get("password") or "")
    if not name or not email or "@" not in email or len(password) < 8:
        return jsonify({
            "ok": False,
            "error": "invalid_registration_data",
            "message": "Informe nome, e-mail valido e senha com pelo menos 8 caracteres.",
        }), 400

    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT id FROM usuarios WHERE LOWER(email) = %s", (email,))
            if cursor.fetchone():
                return jsonify({"ok": False, "error": "registration_unavailable", "message": "Nao foi possivel concluir o cadastro."}), 409
            cursor.execute(
                """
                INSERT INTO usuarios (name, email, phone, password_hash)
                VALUES (%s, %s, %s, %s)
                RETURNING *
                """,
                (name, email, phone, generate_password_hash(password)),
            )
            user = cursor.fetchone()
            cursor.execute(
                """
                INSERT INTO usuario_produtos (usuario_id, product_key, papel, ativo)
                VALUES (%s, %s, 'owner', TRUE)
                ON CONFLICT (usuario_id, product_key) DO UPDATE SET ativo = TRUE
                """,
                (user["id"], product_key),
            )
            cursor.execute(
                """
                INSERT INTO assinaturas
                    (usuario_id, product_key, plano, status, trial_ativo)
                VALUES (%s, %s, 'free', 'trial', TRUE)
                """,
                (user["id"], product_key),
            )
            access_token, refresh_token = issue_auth_tokens(conn, user, product_key)
        conn.commit()
        return jsonify({
            "ok": True,
            "access_token": access_token,
            "refresh_token": refresh_token,
            "expires_in": JWT_ACCESS_TTL_SECONDS,
            "user": public_user_payload(user),
            "product_key": product_key,
        }), 201
    except Exception:
        conn.rollback()
        app.logger.exception("Falha no cadastro de usuario")
        return jsonify({"ok": False, "error": "registration_failed", "message": "Nao foi possivel concluir o cadastro."}), 500
    finally:
        conn.close()


@app.route('/api/v1/auth/login', methods=['POST'])
def api_v1_auth_login():
    payload = request.get_json(silent=True) or {}
    product_key = app_id_to_product(payload.get("app_id"))
    if not product_key:
        return jsonify({"ok": False, "error": "invalid_app_id", "message": "app_id invalido."}), 400

    email = str(payload.get("email") or "").strip().lower()
    password = str(payload.get("password") or "")
    generic_error = {"ok": False, "error": "invalid_credentials", "message": "E-mail ou senha invalidos."}
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM usuarios WHERE LOWER(email) = %s", (email,))
            user = cursor.fetchone()
            now = datetime.datetime.now()
            if not user or not bool_from_db(user.get("ativo")):
                return jsonify(generic_error), 401
            if user.get("locked_until") and user["locked_until"] > now:
                return jsonify({"ok": False, "error": "temporarily_locked", "message": "Login temporariamente bloqueado."}), 429
            if not check_password_hash(user["password_hash"], password):
                attempts = int(user.get("failed_login_attempts") or 0) + 1
                locked_until = now + datetime.timedelta(minutes=AUTH_LOCK_MINUTES) if attempts >= AUTH_MAX_FAILED_ATTEMPTS else None
                cursor.execute(
                    "UPDATE usuarios SET failed_login_attempts = %s, locked_until = %s, updated_at = NOW() WHERE id = %s",
                    (attempts, locked_until, user["id"]),
                )
                conn.commit()
                return jsonify(generic_error), 401

            cursor.execute(
                "SELECT ativo FROM usuario_produtos WHERE usuario_id = %s AND product_key = %s",
                (user["id"], product_key),
            )
            membership = cursor.fetchone()
            if not membership:
                cursor.execute(
                    """
                    INSERT INTO usuario_produtos (usuario_id, product_key, papel, ativo)
                    VALUES (%s, %s, 'owner', TRUE)
                    ON CONFLICT (usuario_id, product_key) DO NOTHING
                    """,
                    (user["id"], product_key),
                )
            elif not bool_from_db(membership.get("ativo")):
                return jsonify({"ok": False, "error": "product_access_blocked"}), 403

            cursor.execute(
                """
                UPDATE usuarios
                SET failed_login_attempts = 0, locked_until = NULL,
                    ultimo_login = NOW(), updated_at = NOW()
                WHERE id = %s
                RETURNING *
                """,
                (user["id"],),
            )
            user = cursor.fetchone()
            access_token, refresh_token = issue_auth_tokens(conn, user, product_key)
        conn.commit()
        return jsonify({
            "ok": True,
            "access_token": access_token,
            "refresh_token": refresh_token,
            "expires_in": JWT_ACCESS_TTL_SECONDS,
            "user": public_user_payload(user),
            "product_key": product_key,
        })
    except Exception:
        conn.rollback()
        app.logger.exception("Falha no login da API")
        return jsonify({"ok": False, "error": "login_failed", "message": "Nao foi possivel realizar o login."}), 500
    finally:
        conn.close()


@app.route('/api/v1/auth/refresh', methods=['POST'])
def api_v1_auth_refresh():
    payload = request.get_json(silent=True) or {}
    refresh_token = str(payload.get("refresh_token") or "")
    if not refresh_token:
        return jsonify({"ok": False, "error": "refresh_token_required"}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT rt.*, u.name, u.email, u.phone, u.ativo
                FROM refresh_tokens rt
                JOIN usuarios u ON u.id = rt.usuario_id
                WHERE rt.token_hash = %s
                  AND rt.revoked_at IS NULL
                  AND rt.expires_at > NOW()
                """,
                (token_hash(refresh_token),),
            )
            row = cursor.fetchone()
            if not row or not bool_from_db(row.get("ativo")):
                return jsonify({"ok": False, "error": "invalid_refresh_token", "message": "Refresh token invalido ou expirado."}), 401
            cursor.execute("UPDATE refresh_tokens SET revoked_at = NOW() WHERE id = %s", (row["id"],))
            user = {"id": row["usuario_id"], "name": row["name"], "email": row["email"], "phone": row["phone"]}
            access_token, new_refresh_token = issue_auth_tokens(conn, user, row["product_key"])
        conn.commit()
        return jsonify({
            "ok": True,
            "access_token": access_token,
            "refresh_token": new_refresh_token,
            "expires_in": JWT_ACCESS_TTL_SECONDS,
        })
    finally:
        conn.close()


@app.route('/api/v1/auth/logout', methods=['POST'])
def api_v1_auth_logout():
    payload = request.get_json(silent=True) or {}
    refresh_token = str(payload.get("refresh_token") or "")
    if refresh_token:
        conn = get_db_connection()
        if conn:
            try:
                with conn.cursor() as cursor:
                    cursor.execute(
                        "UPDATE refresh_tokens SET revoked_at = NOW() WHERE token_hash = %s AND revoked_at IS NULL",
                        (token_hash(refresh_token),),
                    )
                conn.commit()
            finally:
                conn.close()
    return jsonify({"ok": True})


@app.route('/api/v1/auth/forgot-password', methods=['POST'])
def api_v1_auth_forgot_password():
    payload = request.get_json(silent=True) or {}
    email = str(payload.get("email") or "").strip().lower()
    response = {"ok": True, "message": "Se o e-mail estiver cadastrado, as instrucoes de recuperacao serao enviadas."}
    conn = get_db_connection()
    if not conn:
        return jsonify(response)
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT id FROM usuarios WHERE LOWER(email) = %s AND ativo = TRUE", (email,))
            user = cursor.fetchone()
            if user:
                reset_token = create_password_reset_token()
                cursor.execute(
                    """
                    INSERT INTO password_reset_tokens (usuario_id, token_hash, expires_at)
                    VALUES (%s, %s, %s)
                    """,
                    (
                        user["id"],
                        token_hash(reset_token),
                        datetime.datetime.utcnow() + datetime.timedelta(minutes=PASSWORD_RESET_TTL_MINUTES),
                    ),
                )
                try:
                    sent = send_password_reset_email(email, reset_token)
                except Exception:
                    sent = False
                    app.logger.exception("Falha ao enviar e-mail de redefinicao")
                if not sent and not IS_PRODUCTION:
                    response["reset_token"] = reset_token
                if not sent and IS_PRODUCTION:
                    response["message"] = (
                        "A recuperação por e-mail ainda não está configurada. "
                        "Entre em contato com o suporte GestUpSystem."
                    )
        conn.commit()
    finally:
        conn.close()
    return jsonify(response)


@app.route('/api/v1/auth/reset-password', methods=['POST'])
def api_v1_auth_reset_password():
    payload = request.get_json(silent=True) or {}
    reset_token = str(payload.get("token") or "")
    new_password = str(payload.get("new_password") or "")
    ok, message = update_password_from_reset_token(reset_token, new_password)
    return jsonify({"ok": ok, "message": message}), 200 if ok else 400


@app.route('/auth/reset-password', methods=['GET', 'POST'])
def reset_password_page():
    reset_token = request.values.get("token", "")
    message = ""
    success = False
    if request.method == "POST":
        success, message = update_password_from_reset_token(
            reset_token,
            request.form.get("new_password", ""),
        )
    color = "#0f766e" if success else "#b91c1c"
    disabled = "disabled" if success else ""
    return f"""<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Redefinir senha - GestUpSystem</title>
<style>body{{font-family:Arial;background:#f4f7f6;margin:0;padding:24px}}main{{max-width:440px;margin:8vh auto;background:white;padding:28px;border-radius:8px;box-shadow:0 8px 30px #0001}}input,button{{width:100%;box-sizing:border-box;padding:14px;margin-top:12px;border-radius:6px;border:1px solid #bbb}}button{{background:#0f766e;color:white;border:0;font-weight:bold}}p{{color:{color}}}</style>
</head><body><main><h1>GestUpSystem</h1><h2>Redefinir senha</h2>
<p>{message}</p><form method="post"><input type="hidden" name="token" value="{reset_token}">
<input name="new_password" type="password" minlength="8" required placeholder="Nova senha (mínimo 8 caracteres)" {disabled}>
<button type="submit" {disabled}>Salvar nova senha</button></form></main></body></html>"""


@app.route('/api/v1/subscription/me', methods=['GET'])
@require_access_token()
def api_v1_subscription_me():
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        user = fetch_api_user(conn, request.auth_user_id)
        if not user or not bool_from_db(user.get("ativo")):
            return jsonify({"ok": False, "error": "user_not_available"}), 403
        return jsonify(subscription_api_payload(conn, user, request.auth_product_key))
    finally:
        conn.close()


@app.route('/api/v1/subscription/cancel', methods=['POST'])
@require_access_token("prestador")
def api_v1_subscription_cancel():
    conn = get_db_connection()
    if not conn:
        return jsonify({
            "ok": False,
            "error": "database_unavailable",
            "message": "Banco de dados indisponivel.",
        }), 503

    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT id, plano, status, data_fim,
                       mercado_pago_plan_code, mercado_pago_subscription_id
                FROM assinaturas
                WHERE usuario_id=%s
                  AND product_key=%s
                  AND status IN ('active', 'trial', 'pending', 'blocked')
                ORDER BY created_at DESC, id DESC
                """,
                (request.auth_user_id, request.auth_product_key),
            )
            subscriptions = cursor.fetchall()

        if not subscriptions:
            user = fetch_api_user(conn, request.auth_user_id)
            payload = subscription_api_payload(
                conn,
                user,
                request.auth_product_key,
            )
            keeps_access = (
                payload["subscription"].get("status")
                == "cancel_at_period_end"
            )
            payload.update({
                "already_canceled": True,
                "message": (
                    (
                        "A renovacao automatica ja esta cancelada. "
                        "O acesso permanece ate o vencimento informado."
                    )
                    if keeps_access
                    else "A assinatura ja esta cancelada e nao havera novas cobrancas."
                ),
            })
            return jsonify(payload)

        canceled_subscriptions = []
        failures = []
        now = datetime.datetime.now()
        for subscription in subscriptions:
            subscription_id = subscription.get("mercado_pago_subscription_id")
            if subscription_id:
                try:
                    mercado_pago_request(
                        "PUT",
                        f"/preapproval/{subscription_id}",
                        {"status": "cancelled"},
                    )
                except Exception as exc:
                    failures.append({
                        "id": subscription["id"],
                        "message": str(exc),
                    })
                    continue
            paid_until = subscription.get("data_fim")
            if isinstance(paid_until, datetime.date) and not isinstance(
                paid_until,
                datetime.datetime,
            ):
                paid_until = datetime.datetime.combine(
                    paid_until,
                    datetime.time.max,
                )
            keep_access = (
                str(subscription.get("status") or "").lower()
                in {"active", "trial"}
                and paid_until
                and paid_until > now
            )
            canceled_subscriptions.append({
                "id": subscription["id"],
                "status": (
                    "cancel_at_period_end" if keep_access else "canceled"
                ),
                "paid_until": paid_until if keep_access else now,
            })

        if canceled_subscriptions:
            with conn.cursor() as cursor:
                for canceled in canceled_subscriptions:
                    cursor.execute(
                        """
                        UPDATE assinaturas
                        SET status=%s, data_fim=%s,
                            trial_ativo=FALSE,
                            last_payment_status='canceled',
                            updated_at=NOW()
                        WHERE id=%s
                        """,
                        (
                            canceled["status"],
                            canceled["paid_until"],
                            canceled["id"],
                        ),
                    )
                log_server_event(
                    "prestador_assinatura_cancelada",
                    "usuarios",
                    request.auth_user_id,
                    "Assinatura cancelada pelo cliente no aplicativo",
                    {
                        "assinaturas_canceladas": len(canceled_subscriptions),
                        "falhas": len(failures),
                    },
                    conn=conn,
                )
            conn.commit()

        if failures:
            return jsonify({
                "ok": False,
                "error": "subscription_cancel_failed",
                "message": (
                    "Nao foi possivel cancelar todas as cobrancas agora. "
                    "Tente novamente ou fale com o suporte."
                ),
            }), 502

        user = fetch_api_user(conn, request.auth_user_id)
        payload = subscription_api_payload(
            conn,
            user,
            request.auth_product_key,
        )
        expires_at = payload["subscription"].get("expires_at")
        if payload["subscription"].get("status") == "cancel_at_period_end":
            expires_display = expires_at
            parsed_expiration = parse_iso_datetime(expires_at)
            if parsed_expiration:
                expires_display = parsed_expiration.strftime("%d/%m/%Y")
            payload["message"] = (
                "Renovacao automatica cancelada. O plano continua ativo "
                f"ate {expires_display} e nao havera nova cobranca."
            )
        else:
            payload["message"] = (
                "Renovacao cancelada. Nao havera novas cobrancas e seus "
                "dados continuam salvos no plano Free."
            )
        return jsonify(payload)
    except Exception:
        conn.rollback()
        app.logger.exception("Falha ao cancelar assinatura Mercado Pago")
        return jsonify({
            "ok": False,
            "error": "subscription_cancel_failed",
            "message": (
                "Nao foi possivel cancelar a assinatura agora. "
                "Tente novamente em alguns minutos."
            ),
        }), 500
    finally:
        conn.close()


@app.route('/api/v1/subscription/checkout', methods=['POST'])
@require_access_token("prestador")
def api_v1_subscription_checkout():
    if not MERCADO_PAGO_ACCESS_TOKEN:
        return jsonify({
            "ok": False,
            "error": "mercado_pago_not_configured",
            "message": "Mercado Pago ainda não foi configurado no servidor.",
        }), 503
    payload = request.get_json(silent=True) or {}
    plan_code = str(payload.get("plan") or "").strip().lower()
    plan = MERCADO_PAGO_PLANS.get(plan_code)
    if not plan:
        return jsonify({"ok": False, "message": "Plano inválido."}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                "SELECT * FROM usuarios WHERE id=%s FOR UPDATE",
                (request.auth_user_id,),
            )
            user = cursor.fetchone()
        if not user:
            return jsonify({"ok": False, "message": "Conta não encontrada."}), 404

        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT *
                FROM assinaturas
                WHERE usuario_id=%s
                  AND product_key=%s
                  AND status='pending'
                ORDER BY created_at DESC, id DESC
                """,
                (user["id"], request.auth_product_key),
            )
            pending_subscriptions = cursor.fetchall()

        reusable = next(
            (
                item
                for item in pending_subscriptions
                if item.get("mercado_pago_plan_code") == plan_code
                and str(item.get("manage_url") or "").strip()
            ),
            None,
        )
        pending_to_cancel = [
            item
            for item in pending_subscriptions
            if not reusable or item["id"] != reusable["id"]
        ]
        canceled_ids = []
        cancellation_failures = []
        for pending in pending_to_cancel:
            mercado_pago_id = pending.get("mercado_pago_subscription_id")
            if mercado_pago_id:
                try:
                    mercado_pago_request(
                        "PUT",
                        f"/preapproval/{mercado_pago_id}",
                        {"status": "cancelled"},
                    )
                except Exception as exc:
                    cancellation_failures.append({
                        "id": pending["id"],
                        "message": str(exc),
                    })
                    continue
            canceled_ids.append(pending["id"])

        if canceled_ids:
            with conn.cursor() as cursor:
                cursor.execute(
                    """
                    UPDATE assinaturas
                    SET status='canceled', data_fim=NOW(),
                        trial_ativo=FALSE,
                        last_payment_status='canceled',
                        updated_at=NOW()
                    WHERE id = ANY(%s)
                    """,
                    (canceled_ids,),
                )

        if reusable:
            conn.commit()
            return jsonify({
                "ok": True,
                "checkout_url": reusable["manage_url"],
                "subscription_id": reusable.get(
                    "mercado_pago_subscription_id"
                ),
                "reused": True,
                "message": (
                    "Ja existe um pagamento pendente para este plano. "
                    "Reabrimos o mesmo checkout."
                ),
            })

        if cancellation_failures:
            conn.rollback()
            return jsonify({
                "ok": False,
                "error": "pending_checkout_cancel_failed",
                "message": (
                    "Ja existe uma tentativa de assinatura pendente e nao "
                    "foi possivel substitui-la agora. Tente novamente em "
                    "alguns minutos."
                ),
            }), 502

        external_reference = mercado_pago_external_reference(
            user["id"], request.auth_product_key, plan_code
        )
        mp_subscription = mercado_pago_request(
            "POST",
            "/preapproval",
            {
                "reason": f"GestUpSystem Prestador - {plan['label']}",
                "external_reference": external_reference,
                "payer_email": user["email"],
                "auto_recurring": {
                    "frequency": plan["frequency"],
                    "frequency_type": plan["frequency_type"],
                    "transaction_amount": plan["amount"],
                    "currency_id": "BRL",
                },
                "back_url": f"{PUBLIC_BASE_URL}/subscription/return",
                "status": "pending",
            },
        )
        subscription_id = str(mp_subscription.get("id") or "")
        checkout_url = mp_subscription.get("init_point")
        if not subscription_id or not checkout_url:
            raise RuntimeError("Mercado Pago nao retornou o checkout.")
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO assinaturas
                    (usuario_id, product_key, plano, status, origem_pagamento,
                     mercado_pago_subscription_id, mercado_pago_plan_code,
                     external_reference, manage_url, trial_ativo)
                VALUES (%s,%s,%s,'pending','mercado_pago',%s,%s,%s,%s,FALSE)
                """,
                (
                    user["id"], request.auth_product_key, plan["tier"],
                    subscription_id, plan_code, external_reference, checkout_url,
                ),
            )
        conn.commit()
        return jsonify({
            "ok": True,
            "checkout_url": checkout_url,
            "subscription_id": subscription_id,
        })
    except RuntimeError as exc:
        conn.rollback()
        app.logger.exception("Falha ao criar assinatura Mercado Pago")
        return jsonify({
            "ok": False,
            "message": f"Não foi possível iniciar o Mercado Pago: {exc}",
        }), 502
    finally:
        conn.close()


@app.route('/subscription/return')
def subscription_return():
    return """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>GestUpSystem</title>
<style>body{font-family:Arial;text-align:center;padding:12vh 24px;color:#173b37}a{color:#0f766e}</style>
</head><body><h1>Pagamento recebido</h1>
<p>Volte ao GestUpSystem Prestador e toque em “Já paguei, verificar assinatura”.</p>
</body></html>"""


@app.route('/api/v1/webhooks/mercado-pago', methods=['POST'])
def mercado_pago_webhook():
    event = request.get_json(silent=True) or {}
    event_data = event.get("data")
    if not isinstance(event_data, dict):
        event_data = {}
    data_id = (
        request.args.get("data.id")
        or request.args.get("id")
        or event_data.get("id")
    )
    if not MERCADO_PAGO_WEBHOOK_SECRET:
        app.logger.error("Webhook Mercado Pago recebido sem secret configurado")
        return jsonify({"ok": False}), 503
    try:
        WebhookSignatureValidator.validate(
            request.headers.get("x-signature"),
            request.headers.get("x-request-id"),
            str(data_id or ""),
            MERCADO_PAGO_WEBHOOK_SECRET,
        )
    except (InvalidWebhookSignatureError, TypeError, ValueError):
        return jsonify({"ok": False, "error": "invalid_signature"}), 401

    topic = str(event.get("type") or request.args.get("type") or "")
    try:
        payment_status = None
        if topic == "subscription_authorized_payment":
            invoice = mercado_pago_request("GET", f"/authorized_payments/{data_id}")
            payment_status = str(
                invoice.get("status") or invoice.get("summarized") or ""
            )
            preapproval_id = invoice.get("preapproval_id")
            subscription = mercado_pago_request(
                "GET", f"/preapproval/{preapproval_id}"
            )
        else:
            subscription = mercado_pago_request(
                "GET", f"/preapproval/{data_id}"
            )
        conn = get_db_connection()
        if not conn:
            return jsonify({"ok": False}), 503
        try:
            sync_mercado_pago_subscription(conn, subscription, payment_status)
            conn.commit()
        finally:
            conn.close()
        return jsonify({"ok": True})
    except Exception:
        app.logger.exception("Falha ao processar Webhook Mercado Pago")
        return jsonify({"ok": False}), 500


@app.route('/api/v1/prestador/backup/upload', methods=['POST'])
@require_access_token("prestador")
def api_v1_prestador_backup_upload():
    uploaded = request.files.get("file") or request.files.get("backup")
    if not uploaded or not uploaded.filename:
        return jsonify({"ok": False, "error": "backup_required", "message": "Arquivo de backup obrigatorio."}), 400
    safe_name = safe_filename(uploaded.filename, "backup")
    stored_name = f"{datetime.datetime.utcnow().strftime('%Y%m%d%H%M%S')}_{uuid.uuid4().hex[:8]}_{safe_name}"
    target = prestador_backup_dir(request.auth_user_id) / stored_name
    uploaded.save(target)
    checksum = file_sha256(target)
    size = target.stat().st_size
    rel_path = str(target.relative_to(ensure_storage_dirs()))
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                INSERT INTO prestador_backups
                    (usuario_id, product_key, filename, storage_path, tamanho_bytes, checksum)
                VALUES (%s, 'prestador', %s, %s, %s, %s)
                RETURNING *
                """,
                (request.auth_user_id, safe_name, rel_path, size, checksum),
            )
            backup = cursor.fetchone()
        conn.commit()
        return jsonify({
            "ok": True,
            "backup": {
                "id": backup["id"],
                "filename": backup["filename"],
                "size": backup["tamanho_bytes"],
                "checksum": backup["checksum"],
                "created_at": backup["created_at"].isoformat() if backup.get("created_at") else None,
            },
        }), 201
    finally:
        conn.close()


@app.route('/api/v1/prestador/backup/list', methods=['GET'])
@require_access_token("prestador")
def api_v1_prestador_backup_list():
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT id, filename, tamanho_bytes, checksum, created_at
                FROM prestador_backups
                WHERE usuario_id = %s AND product_key = 'prestador'
                ORDER BY created_at DESC, id DESC
                LIMIT 100
                """,
                (request.auth_user_id,),
            )
            backups = cursor.fetchall()
        return jsonify({
            "ok": True,
            "backups": [
                {
                    "id": row["id"],
                    "filename": row["filename"],
                    "size": row["tamanho_bytes"],
                    "checksum": row["checksum"],
                    "created_at": row["created_at"].isoformat() if row.get("created_at") else None,
                }
                for row in backups
            ],
        })
    finally:
        conn.close()


@app.route('/api/v1/prestador/backup/download/<int:backup_id>', methods=['GET'])
@require_access_token("prestador")
def api_v1_prestador_backup_download(backup_id):
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT *
                FROM prestador_backups
                WHERE id = %s AND usuario_id = %s AND product_key = 'prestador'
                """,
                (backup_id, request.auth_user_id),
            )
            backup = cursor.fetchone()
        if not backup:
            return jsonify({"ok": False, "error": "backup_not_found"}), 404
        file_path = ensure_storage_dirs() / backup["storage_path"]
        if not file_path.exists():
            return jsonify({"ok": False, "error": "backup_file_missing"}), 404
        return send_file(file_path, as_attachment=True, download_name=backup["filename"])
    finally:
        conn.close()


@app.route('/api/v1/prestador/sync/status', methods=['POST'])
@require_access_token("prestador")
def api_v1_prestador_sync_status():
    payload = request.get_json(silent=True) or {}
    device_id = str(payload.get("device_id") or "").strip()
    app_version = str(payload.get("app_version") or "").strip()
    payload_resumo = {
        "tables": payload.get("tables"),
        "counts": payload.get("counts"),
        "last_local_update": payload.get("last_local_update"),
    }
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "error": "database_unavailable"}), 503
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                INSERT INTO prestador_sync
                    (usuario_id, product_key, device_id, app_version, last_sync_at, payload_resumo)
                VALUES (%s, 'prestador', %s, %s, NOW(), %s)
                RETURNING *
                """,
                (request.auth_user_id, device_id, app_version, Json(payload_resumo)),
            )
            sync = cursor.fetchone()
        conn.commit()
        return jsonify({
            "ok": True,
            "sync": {
                "id": sync["id"],
                "device_id": sync["device_id"],
                "app_version": sync["app_version"],
                "last_sync_at": sync["last_sync_at"].isoformat() if sync.get("last_sync_at") else None,
            },
        })
    finally:
        conn.close()


@app.route('/admin/login', methods=['GET', 'POST'])
def login():
    error = None
    if request.method == 'POST':
        if request.form['password'] == ADMIN_PASSWORD:
            session['logged_in'] = True
            session.setdefault('current_product', 'vehicles')
            return redirect(url_for('admin_products'))
        else:
            error = 'Senha inválida. Tente novamente.'
    return render_template('login.html', error=error)

@app.route('/admin/logout')
def logout():
    session.pop('logged_in', None)
    session.pop('current_product', None)
    flash('Você saiu da sua conta.', 'info')
    return redirect(url_for('login'))

@app.route('/admin/products')
@login_required
def admin_products():
    return render_template("admin/products.html", products=PRODUCT_NAMES)


@app.route('/admin/select-product/<product_key>')
@login_required
def admin_select_product(product_key):
    if product_key not in PRODUCT_NAMES:
        abort(404)
    session['current_product'] = product_key
    if product_key == 'prestador':
        return redirect(url_for('admin_prestador'))
    return redirect(url_for('dashboard'))


@app.route('/admin/prestador')
@login_required
def admin_prestador():
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao", 500
    stats = {
        "usuarios": 0,
        "assinaturas_ativas": 0,
        "assinaturas_trial": 0,
        "backups": 0,
        "syncs": 0,
    }
    recent_users = []
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT COUNT(*) AS total
                FROM usuario_produtos
                WHERE product_key = 'prestador' AND ativo = TRUE
                """
            )
            stats["usuarios"] = cursor.fetchone()["total"]
            cursor.execute(
                """
                SELECT status, COUNT(*) AS total
                FROM assinaturas
                WHERE product_key = 'prestador'
                GROUP BY status
                """
            )
            for row in cursor.fetchall():
                if row["status"] == "active":
                    stats["assinaturas_ativas"] = row["total"]
                if row["status"] == "trial":
                    stats["assinaturas_trial"] = row["total"]
            cursor.execute("SELECT COUNT(*) AS total FROM prestador_backups")
            stats["backups"] = cursor.fetchone()["total"]
            cursor.execute("SELECT COUNT(*) AS total FROM prestador_sync")
            stats["syncs"] = cursor.fetchone()["total"]
            cursor.execute(
                """
                SELECT u.id, u.name, u.email, u.created_at, up.papel
                FROM usuario_produtos up
                JOIN usuarios u ON u.id = up.usuario_id
                WHERE up.product_key = 'prestador'
                ORDER BY u.created_at DESC
                LIMIT 10
                """
            )
            recent_users = cursor.fetchall()
        return render_template("admin/prestador_dashboard.html", stats=stats, recent_users=recent_users)
    finally:
        conn.close()


@app.route('/admin/prestador/users')
@login_required
def admin_prestador_users():
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT u.id, u.name, u.email, u.phone, u.ativo, u.email_verified,
                       u.created_at, u.ultimo_login, up.papel
                FROM usuario_produtos up
                JOIN usuarios u ON u.id = up.usuario_id
                WHERE up.product_key = 'prestador'
                ORDER BY u.created_at DESC
                """
            )
            users = cursor.fetchall()
        return render_template("admin/prestador_users.html", users=users)
    finally:
        conn.close()


@app.route('/admin/prestador/users/<int:user_id>/delete', methods=['POST'])
@login_required
def admin_prestador_user_delete(user_id):
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        flash("Banco de dados indisponivel.", "danger")
        return redirect(url_for("admin_prestador_users"))

    user = None
    backup_paths = []
    mercado_pago_ids = []
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT u.*
                FROM usuarios u
                JOIN usuario_produtos up ON up.usuario_id = u.id
                WHERE u.id = %s AND up.product_key = 'prestador'
                """,
                (user_id,),
            )
            user = cursor.fetchone()
            if not user:
                flash("Cliente Prestador nao encontrado.", "warning")
                return redirect(url_for("admin_prestador_users"))

            cursor.execute(
                """
                SELECT storage_path
                FROM prestador_backups
                WHERE usuario_id = %s AND product_key = 'prestador'
                """,
                (user_id,),
            )
            backup_paths = [
                row["storage_path"]
                for row in cursor.fetchall()
                if row.get("storage_path")
            ]
            cursor.execute(
                """
                SELECT DISTINCT mercado_pago_subscription_id
                FROM assinaturas
                WHERE usuario_id = %s
                  AND product_key = 'prestador'
                  AND mercado_pago_subscription_id IS NOT NULL
                  AND status IN ('active', 'trial', 'pending', 'blocked')
                """,
                (user_id,),
            )
            mercado_pago_ids = [
                row["mercado_pago_subscription_id"]
                for row in cursor.fetchall()
                if row.get("mercado_pago_subscription_id")
            ]

        for subscription_id in mercado_pago_ids:
            mercado_pago_request(
                "PUT",
                f"/preapproval/{subscription_id}",
                {"status": "cancelled"},
            )

        with conn.cursor() as cursor:
            log_server_event(
                "prestador_cliente_excluido",
                "usuarios",
                user_id,
                "Cliente removido do GestUpSystem Prestador",
                {
                    "email": user.get("email"),
                    "assinaturas_canceladas": len(mercado_pago_ids),
                },
                conn=conn,
            )
            cursor.execute(
                "DELETE FROM prestador_backups WHERE usuario_id=%s AND product_key='prestador'",
                (user_id,),
            )
            cursor.execute(
                "DELETE FROM prestador_sync WHERE usuario_id=%s AND product_key='prestador'",
                (user_id,),
            )
            cursor.execute(
                "DELETE FROM refresh_tokens WHERE usuario_id=%s AND product_key='prestador'",
                (user_id,),
            )
            cursor.execute(
                "DELETE FROM assinaturas WHERE usuario_id=%s AND product_key='prestador'",
                (user_id,),
            )
            cursor.execute(
                "DELETE FROM usuario_produtos WHERE usuario_id=%s AND product_key='prestador'",
                (user_id,),
            )
            cursor.execute(
                "SELECT COUNT(*) FROM usuario_produtos WHERE usuario_id=%s",
                (user_id,),
            )
            if cursor.fetchone()[0] == 0:
                cursor.execute("DELETE FROM usuarios WHERE id=%s", (user_id,))
        conn.commit()

        data_root = ensure_storage_dirs()
        for relative_path in backup_paths:
            candidate = data_root / str(relative_path)
            if is_safe_child_path(data_root, candidate) and candidate.exists():
                try:
                    candidate.unlink()
                except OSError:
                    app.logger.warning(
                        "Nao foi possivel remover backup do cliente: %s",
                        candidate,
                    )
        user_backup_dir = data_root / "prestador_backups" / str(user_id)
        if is_safe_child_path(data_root, user_backup_dir):
            shutil.rmtree(user_backup_dir, ignore_errors=True)

        flash(
            f"Cliente {user.get('email')} removido do Prestador.",
            "warning",
        )
    except Exception as exc:
        conn.rollback()
        app.logger.exception("Erro ao excluir cliente Prestador")
        flash(
            f"Nao foi possivel excluir o cliente. Nenhum dado foi removido: {exc}",
            "danger",
        )
    finally:
        conn.close()
    return redirect(url_for("admin_prestador_users"))


@app.route('/admin/prestador/subscriptions')
@login_required
def admin_prestador_subscriptions():
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT a.*, u.name, u.email
                FROM assinaturas a
                JOIN usuarios u ON u.id = a.usuario_id
                WHERE a.product_key = 'prestador'
                ORDER BY a.created_at DESC, a.id DESC
                """
            )
            subscriptions = cursor.fetchall()
        return render_template(
            "admin/prestador_subscriptions.html",
            subscriptions=subscriptions,
            plan_options=PRESTADOR_ADMIN_PLANS,
            status_options=PRESTADOR_ADMIN_STATUSES,
        )
    finally:
        conn.close()


@app.route('/admin/prestador/subscriptions/<int:subscription_id>/update', methods=['POST'])
@login_required
def admin_prestador_subscription_update(subscription_id):
    session['current_product'] = 'prestador'
    plan = normalize_prestador_admin_plan(request.form.get("plan"))
    status = normalize_prestador_admin_status(request.form.get("status"))
    expires_raw = str(request.form.get("expires_at") or "").strip()
    expires_at = None
    if expires_raw:
        try:
            expires_at = datetime.datetime.strptime(
                expires_raw,
                "%Y-%m-%d",
            ).replace(hour=23, minute=59, second=59)
        except ValueError:
            flash("Data de vencimento invalida.", "danger")
            return redirect(url_for("admin_prestador_subscriptions"))
    if not plan or not status:
        flash("Plano ou status invalido.", "danger")
        return redirect(url_for("admin_prestador_subscriptions"))

    conn = get_db_connection()
    if not conn:
        flash("Banco de dados indisponivel.", "danger")
        return redirect(url_for("admin_prestador_subscriptions"))
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                UPDATE assinaturas
                SET plano=%s, status=%s, data_fim=%s,
                    trial_ativo=%s, origem_pagamento='admin_manual',
                    updated_at=NOW()
                WHERE id=%s AND product_key='prestador'
                RETURNING usuario_id, mercado_pago_subscription_id
                """,
                (
                    plan,
                    status,
                    expires_at,
                    status == "trial",
                    subscription_id,
                ),
            )
            updated = cursor.fetchone()
            if not updated:
                flash("Assinatura nao encontrada.", "warning")
                return redirect(url_for("admin_prestador_subscriptions"))
            log_server_event(
                "prestador_assinatura_alterada",
                "assinaturas",
                subscription_id,
                "Plano alterado manualmente no painel",
                {
                    "plan": plan,
                    "status": status,
                    "expires_at": expires_at.isoformat() if expires_at else None,
                    "mercado_pago_vinculado": bool(
                        updated.get("mercado_pago_subscription_id")
                    ),
                },
                conn=conn,
            )
        conn.commit()
        flash("Plano e status atualizados com sucesso.", "success")
    except Exception as exc:
        conn.rollback()
        app.logger.exception("Erro ao alterar assinatura Prestador")
        flash(f"Erro ao alterar assinatura: {exc}", "danger")
    finally:
        conn.close()
    return redirect(url_for("admin_prestador_subscriptions"))


@app.route('/admin/prestador/plans')
@login_required
def admin_prestador_plans():
    session['current_product'] = 'prestador'
    return render_template("admin/prestador_plans.html", plan_features=PRESTADOR_PLAN_FEATURES)


@app.route('/admin/prestador/backups')
@login_required
def admin_prestador_backups():
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT b.*, u.name, u.email
                FROM prestador_backups b
                JOIN usuarios u ON u.id = b.usuario_id
                WHERE b.product_key = 'prestador'
                ORDER BY b.created_at DESC
                """
            )
            backups = cursor.fetchall()
        return render_template("admin/prestador_backups.html", backups=backups)
    finally:
        conn.close()


@app.route('/admin/prestador/sync')
@login_required
def admin_prestador_sync():
    session['current_product'] = 'prestador'
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT s.*, u.name, u.email
                FROM prestador_sync s
                JOIN usuarios u ON u.id = s.usuario_id
                WHERE s.product_key = 'prestador'
                ORDER BY s.last_sync_at DESC NULLS LAST, s.created_at DESC
                """
            )
            syncs = cursor.fetchall()
        return render_template("admin/prestador_sync.html", syncs=syncs)
    finally:
        conn.close()


@app.route('/admin/dashboard')
@login_required
def dashboard():
    session['current_product'] = 'vehicles'
    conn = get_db_connection()
    if not conn: return "Erro de conexão", 500
    
    stats = {}
    vencendo_em_breve = []
    finance = get_financial_summary("mes_atual")
    
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT COUNT(*) as total FROM clientes")
            stats['clientes'] = cursor.fetchone()['total']
            
            cursor.execute("SELECT COUNT(*) as total FROM licencas WHERE status = 'ATIVA'")
            stats['ativas'] = cursor.fetchone()['total']
            
            cursor.execute("SELECT COUNT(*) as total FROM trials")
            stats['trials_total'] = cursor.fetchone()['total']

            # --- CÁLCULO DINÂMICO DA RECEITA MENSAL ---
            # Soma: Se mensal, valor integral. Se anual, valor / 12.
            stats["leads_novos"] = 0
            stats["leads_ultimos_7_dias"] = 0
            stats["leads_convertidos"] = 0
            stats["leads_sem_contato"] = 0
            if table_exists(conn, "trials_leads"):
                cursor.execute(
                    """
                    SELECT
                        COUNT(*) FILTER (WHERE status = 'novo') AS novos,
                        COUNT(*) FILTER (WHERE primeiro_envio_em >= NOW() - INTERVAL '7 days') AS ultimos_7_dias,
                        COUNT(*) FILTER (WHERE status = 'convertido' OR convertido_cliente_id IS NOT NULL) AS convertidos,
                        COUNT(*) FILTER (WHERE status IN ('novo', 'sem_resposta')) AS sem_contato
                    FROM trials_leads
                    """
                )
                lead_stats = cursor.fetchone() or {}
                stats["leads_novos"] = lead_stats.get("novos") or 0
                stats["leads_ultimos_7_dias"] = lead_stats.get("ultimos_7_dias") or 0
                stats["leads_convertidos"] = lead_stats.get("convertidos") or 0
                stats["leads_sem_contato"] = lead_stats.get("sem_contato") or 0

            stats["anuncios"] = get_announcements_summary(conn)

            cursor.execute("""
                SELECT SUM(
                    CASE 
                        WHEN plano = 'MENSAL' THEN valor
                        WHEN plano = 'ANUAL' THEN valor / 12.0
                        ELSE 0 
                    END
                ) as receita_total
                FROM licencas 
                WHERE status = 'ATIVA'
            """)
            resultado_receita = cursor.fetchone()
            receita_mensal = resultado_receita['receita_total'] if resultado_receita['receita_total'] else 0
            stats['receita_mensal'] = f"{float(receita_mensal):.2f}".replace('.', ',')

            hoje = business_today()
            limite = hoje + datetime.timedelta(days=7)
            cursor.execute("""
                SELECT l.*, c.nome as cliente_nome 
                FROM licencas l 
                JOIN clientes c ON l.cliente_id = c.id
                WHERE l.status = 'ATIVA' 
                AND l.data_expiracao BETWEEN %s AND %s
                ORDER BY l.data_expiracao ASC
            """, (hoje, limite))
            vencendo_em_breve = cursor.fetchall()

    except Exception as e:
        print(f"Erro no dashboard: {e}")
    finally:
        conn.close()
        
    return render_template('dashboard.html', stats=stats, finance=finance, vencendo=vencendo_em_breve)


def default_announcement_html():
    return """<div style="font-family: Arial; text-align:center; padding:30px;">
  <h1>Tenha um site para sua loja</h1>
  <p>Divulgue seus veiculos online e receba clientes pelo WhatsApp.</p>
  <a href="https://wa.me/55SEUNUMERO?text=Quero%20saber%20sobre%20aluguel%20de%20site"
     style="display:inline-block; padding:14px 22px; background:#16a34a; color:white; border-radius:8px; text-decoration:none;">
     Chamar no WhatsApp
  </a>
</div>"""


def announcement_datetime_input(value):
    if not value:
        return ""
    if isinstance(value, datetime.datetime):
        return value.strftime("%Y-%m-%dT%H:%M")
    parsed = parse_datetime_value(value)
    return parsed.strftime("%Y-%m-%dT%H:%M") if parsed else ""


app.jinja_env.filters["datetime_local"] = announcement_datetime_input


def announcement_from_form(form):
    data_inicio = parse_datetime_value(form.get("data_inicio"))
    data_fim = parse_datetime_value(form.get("data_fim"))
    errors = []
    titulo = str(form.get("titulo") or "").strip()
    html_content = str(form.get("html_content") or "").strip()
    if not titulo:
        errors.append("Informe o titulo do anuncio.")
    if not html_content:
        errors.append("Informe o HTML do anuncio.")
    if data_inicio and data_fim and data_fim < data_inicio:
        errors.append("A data final precisa ser maior ou igual a data inicial.")

    data = {
        "titulo": titulo,
        "html_content": html_content,
        "status": normalize_choice(form.get("status"), ANNOUNCEMENT_STATUSES, "rascunho"),
        "prioridade": parse_int_value(form.get("prioridade"), 0, minimum=0),
        "data_inicio": data_inicio,
        "data_fim": data_fim,
        "fechar_apos_segundos": parse_int_value(form.get("fechar_apos_segundos"), 5, minimum=0, maximum=3600),
        "largura": parse_int_value(form.get("largura"), 760, minimum=320, maximum=2400),
        "altura": parse_int_value(form.get("altura"), 560, minimum=240, maximum=1800),
        "sempre_no_topo": parse_bool_value(form.get("sempre_no_topo"), False),
        "exibir_uma_vez_por_instalacao": parse_bool_value(form.get("exibir_uma_vez_por_instalacao"), False),
        "exibir_uma_vez_por_versao": parse_bool_value(form.get("exibir_uma_vez_por_versao"), False),
        "target_tipo": normalize_choice(form.get("target_tipo"), ANNOUNCEMENT_TARGET_TYPES, "todos"),
        "target_valor": str(form.get("target_valor") or "").strip() or None,
        "observacoes": str(form.get("observacoes") or "").strip() or None,
    }
    if data["target_tipo"] != "todos" and not data["target_valor"]:
        errors.append("Informe o valor do publico alvo ou selecione todos.")
    return data, errors


def fetch_announcement(conn, anuncio_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT * FROM anuncios_remotos WHERE id = %s", (anuncio_id,))
        return cursor.fetchone()


def fetch_announcement_assets(conn, anuncio_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "SELECT * FROM anuncio_assets WHERE anuncio_id = %s ORDER BY criado_em DESC, id DESC",
            (anuncio_id,),
        )
        return cursor.fetchall()


def fetch_announcement_metrics(conn, anuncio_id):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            """
            SELECT
                COUNT(*) FILTER (WHERE tipo_evento = 'exibido') AS visualizacoes,
                COUNT(*) FILTER (WHERE tipo_evento = 'visto') AS vistos,
                COUNT(*) FILTER (WHERE tipo_evento = 'fechado') AS fechamentos,
                COUNT(*) FILTER (WHERE tipo_evento IN ('clique_whatsapp', 'clique_link')) AS cliques,
                COUNT(*) FILTER (WHERE tipo_evento = 'erro_exibicao') AS erros
            FROM anuncio_eventos
            WHERE anuncio_id = %s
            """,
            (anuncio_id,),
        )
        return cursor.fetchone() or {}


def announcement_is_current(anuncio):
    now = datetime.datetime.now()
    return (
        anuncio
        and anuncio.get("status") == "ativo"
        and (not anuncio.get("data_inicio") or anuncio["data_inicio"] <= now)
        and (not anuncio.get("data_fim") or anuncio["data_fim"] >= now)
    )


def resolve_payload_plan(conn, payload):
    plan = str(payload.get("plano") or "").strip()
    if plan:
        return plan
    chave = payload.get("chave_licenca") or payload.get("chave")
    hardware_id = payload.get("hardware_id") or payload.get("hwid")
    if not chave and not hardware_id:
        return ""
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        if chave:
            cursor.execute("SELECT plano FROM licencas WHERE chave_licenca = %s LIMIT 1", (chave,))
        else:
            cursor.execute("SELECT plano FROM licencas WHERE hardware_id = %s LIMIT 1", (hardware_id,))
        row = cursor.fetchone()
        return row["plano"] if row else ""


def announcement_target_matches(conn, anuncio, payload):
    target_tipo = str(anuncio.get("target_tipo") or "todos").strip().lower()
    target_valor = str(anuncio.get("target_valor") or "").strip().lower()
    if target_tipo == "todos":
        return True
    if not target_valor:
        return False

    if target_tipo == "licenca":
        return target_valor == str(payload.get("chave_licenca") or payload.get("chave") or "").strip().lower()
    if target_tipo == "documento":
        return normalize_document(target_valor) == normalize_document(payload.get("documento_loja") or payload.get("documento"))
    if target_tipo == "plano":
        return target_valor == str(resolve_payload_plan(conn, payload) or "").strip().lower()
    if target_tipo == "cidade":
        return target_valor == str(payload.get("cidade") or "").strip().lower()
    if target_tipo == "estado":
        return target_valor == str(payload.get("estado") or "").strip().lower()
    if target_tipo == "app_version":
        return target_valor == str(payload.get("app_version") or "").strip().lower()
    return False


def announcement_period_matches(anuncio, now=None):
    now = now or datetime.datetime.now()
    return (
        (not anuncio.get("data_inicio") or anuncio["data_inicio"] <= now)
        and (not anuncio.get("data_fim") or anuncio["data_fim"] >= now)
    )


@app.route('/admin/announcements')
@login_required
def admin_announcements():
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT
                    a.*,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento = 'exibido') AS visualizacoes,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento = 'visto') AS vistos,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento = 'fechado') AS fechamentos,
                    COUNT(e.id) FILTER (WHERE e.tipo_evento IN ('clique_whatsapp', 'clique_link')) AS cliques
                FROM anuncios_remotos a
                LEFT JOIN anuncio_eventos e ON e.anuncio_id = a.id
                GROUP BY a.id
                ORDER BY a.prioridade DESC, a.criado_em DESC
                """
            )
            anuncios = cursor.fetchall()
        return render_template("admin/announcements_list.html", anuncios=anuncios)
    finally:
        conn.close()


@app.route('/admin/announcements/new', methods=['GET', 'POST'])
@login_required
def admin_announcement_new():
    if request.method == "GET":
        now = datetime.datetime.now().replace(second=0, microsecond=0)
        anuncio = {
            "titulo": "",
            "html_content": default_announcement_html(),
            "status": "rascunho",
            "prioridade": 0,
            "data_inicio": now,
            "data_fim": now + datetime.timedelta(days=30),
            "fechar_apos_segundos": 5,
            "largura": 760,
            "altura": 560,
            "sempre_no_topo": True,
            "exibir_uma_vez_por_instalacao": False,
            "exibir_uma_vez_por_versao": False,
            "target_tipo": "todos",
            "target_valor": "",
            "observacoes": "",
        }
        return render_template("admin/announcement_form.html", anuncio=anuncio, assets=[], metrics={}, is_new=True)

    data, errors = announcement_from_form(request.form)
    if errors:
        for error in errors:
            flash(error, "danger")
        return render_template("admin/announcement_form.html", anuncio=data, assets=[], metrics={}, is_new=True), 400

    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                INSERT INTO anuncios_remotos
                    (titulo, slug, html_content, status, prioridade, data_inicio, data_fim,
                     fechar_apos_segundos, largura, altura, sempre_no_topo,
                     exibir_uma_vez_por_instalacao, exibir_uma_vez_por_versao,
                     target_tipo, target_valor, criado_por, observacoes)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING *
                """,
                (
                    data["titulo"],
                    f"{announcement_slug_from_title(data['titulo'])}-{uuid.uuid4().hex[:8]}",
                    data["html_content"],
                    data["status"],
                    data["prioridade"],
                    data["data_inicio"],
                    data["data_fim"],
                    data["fechar_apos_segundos"],
                    data["largura"],
                    data["altura"],
                    data["sempre_no_topo"],
                    data["exibir_uma_vez_por_instalacao"],
                    data["exibir_uma_vez_por_versao"],
                    data["target_tipo"],
                    data["target_valor"],
                    "admin",
                    data["observacoes"],
                ),
            )
            anuncio = cursor.fetchone()
            build_anuncio_public_html(anuncio)
            uploaded = request.files.get("asset")
            if uploaded and uploaded.filename:
                save_anuncio_asset(conn, anuncio["id"], uploaded)
        conn.commit()
        flash("Anuncio criado com sucesso.", "success")
        return redirect(url_for("admin_announcement_detail", id=anuncio["id"]))
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao criar anuncio: {exc}", "danger")
        return render_template("admin/announcement_form.html", anuncio=data, assets=[], metrics={}, is_new=True), 400
    finally:
        conn.close()


@app.route('/admin/announcements/<int:id>')
@login_required
def admin_announcement_detail(id):
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        anuncio = fetch_announcement(conn, id)
        if not anuncio:
            abort(404)
        return render_template(
            "admin/announcement_form.html",
            anuncio=anuncio,
            assets=fetch_announcement_assets(conn, id),
            metrics=fetch_announcement_metrics(conn, id),
            is_new=False,
        )
    finally:
        conn.close()


@app.route('/admin/announcements/<int:id>/edit', methods=['POST'])
@login_required
def admin_announcement_edit(id):
    data, errors = announcement_from_form(request.form)
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        anuncio = fetch_announcement(conn, id)
        if not anuncio:
            abort(404)
        if errors:
            for error in errors:
                flash(error, "danger")
            return render_template(
                "admin/announcement_form.html",
                anuncio={**anuncio, **data},
                assets=fetch_announcement_assets(conn, id),
                metrics=fetch_announcement_metrics(conn, id),
                is_new=False,
            ), 400
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                UPDATE anuncios_remotos
                SET titulo = %s,
                    html_content = %s,
                    status = %s,
                    prioridade = %s,
                    data_inicio = %s,
                    data_fim = %s,
                    fechar_apos_segundos = %s,
                    largura = %s,
                    altura = %s,
                    sempre_no_topo = %s,
                    exibir_uma_vez_por_instalacao = %s,
                    exibir_uma_vez_por_versao = %s,
                    target_tipo = %s,
                    target_valor = %s,
                    observacoes = %s,
                    atualizado_em = NOW()
                WHERE id = %s
                RETURNING *
                """,
                (
                    data["titulo"],
                    data["html_content"],
                    data["status"],
                    data["prioridade"],
                    data["data_inicio"],
                    data["data_fim"],
                    data["fechar_apos_segundos"],
                    data["largura"],
                    data["altura"],
                    data["sempre_no_topo"],
                    data["exibir_uma_vez_por_instalacao"],
                    data["exibir_uma_vez_por_versao"],
                    data["target_tipo"],
                    data["target_valor"],
                    data["observacoes"],
                    id,
                ),
            )
            updated = cursor.fetchone()
            build_anuncio_public_html(updated)
            uploaded = request.files.get("asset")
            if uploaded and uploaded.filename:
                save_anuncio_asset(conn, id, uploaded)
                clean_old_anuncio_assets(conn, id)
        conn.commit()
        flash("Anuncio atualizado.", "success")
        return redirect(url_for("admin_announcement_detail", id=id))
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao atualizar anuncio: {exc}", "danger")
        return redirect(url_for("admin_announcement_detail", id=id))
    finally:
        conn.close()


@app.route('/admin/announcements/<int:id>/delete', methods=['POST'])
@login_required
def admin_announcement_delete(id):
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        anuncio = fetch_announcement(conn, id)
        if not anuncio:
            abort(404)
        with conn.cursor() as cursor:
            cursor.execute("DELETE FROM anuncios_remotos WHERE id = %s", (id,))
        conn.commit()
        shutil.rmtree(get_anuncio_dir(id), ignore_errors=True)
        flash("Anuncio removido.", "success")
        return redirect(url_for("admin_announcements"))
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao remover anuncio: {exc}", "danger")
        return redirect(url_for("admin_announcement_detail", id=id))
    finally:
        conn.close()


@app.route('/admin/announcements/<int:id>/toggle', methods=['POST'])
@login_required
def admin_announcement_toggle(id):
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        anuncio = fetch_announcement(conn, id)
        if not anuncio:
            abort(404)
        novo_status = "pausado" if anuncio["status"] == "ativo" else "ativo"
        with conn.cursor() as cursor:
            cursor.execute("UPDATE anuncios_remotos SET status = %s, atualizado_em = NOW() WHERE id = %s", (novo_status, id))
        conn.commit()
        flash(f"Anuncio {'pausado' if novo_status == 'pausado' else 'ativado'}.", "success")
    finally:
        conn.close()
    return redirect(url_for("admin_announcements"))


@app.route('/admin/announcements/<int:id>/upload-asset', methods=['POST'])
@login_required
def admin_announcement_upload_asset(id):
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        if not fetch_announcement(conn, id):
            abort(404)
        uploaded = request.files.get("asset")
        if not uploaded or not uploaded.filename:
            flash("Selecione um arquivo para enviar.", "danger")
            return redirect(url_for("admin_announcement_detail", id=id))
        saved = save_anuncio_asset(conn, id, uploaded)
        clean_old_anuncio_assets(conn, id)
        conn.commit()
        flash(f"{len(saved)} asset(s) enviado(s).", "success")
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao enviar asset: {exc}", "danger")
    finally:
        conn.close()
    return redirect(url_for("admin_announcement_detail", id=id))


@app.route('/admin/announcements/<int:id>/preview')
@login_required
def admin_announcement_preview(id):
    conn = get_db_connection()
    if not conn:
        return "Erro ao conectar ao banco de dados.", 500
    try:
        anuncio = fetch_announcement(conn, id)
        if not anuncio:
            abort(404)
        return render_template("admin/announcement_preview.html", anuncio=anuncio)
    finally:
        conn.close()


def send_announcement_asset(anuncio_id, filename):
    assets_dir = get_anuncio_assets_dir(anuncio_id)
    relative = Path(str(filename or "").replace("\\", "/"))
    if relative.is_absolute() or ".." in relative.parts:
        abort(404)
    file_path = assets_dir / relative
    if not file_path.exists() or not file_path.is_file() or not is_safe_child_path(assets_dir, file_path):
        abort(404)
    mime_type = mimetypes.guess_type(str(file_path))[0] or "application/octet-stream"
    return send_file(file_path, mimetype=mime_type, conditional=True)


@app.route('/announcements/assets/<int:anuncio_id>/<path:filename>')
def announcement_asset(anuncio_id, filename):
    return send_announcement_asset(anuncio_id, filename)


@app.route('/admin/announcements/asset/<int:anuncio_id>/<path:filename>')
@login_required
def admin_announcement_asset(anuncio_id, filename):
    return send_announcement_asset(anuncio_id, filename)


@app.route('/announcements/view/<int:anuncio_id>')
def announcement_view(anuncio_id):
    conn = get_db_connection()
    if not conn:
        return "Erro de conexao.", 500
    try:
        anuncio = fetch_announcement(conn, anuncio_id)
        if not anuncio:
            abort(404)
        if not announcement_is_current(anuncio):
            return render_template("announcement_view.html", anuncio=anuncio, unavailable=True), 200
        return render_template("announcement_view.html", anuncio=anuncio, unavailable=False)
    finally:
        conn.close()


@app.route('/api/announcements/check', methods=['POST'])
@require_hmac_signature
def api_announcements_check():
    payload = request.get_json(silent=True) or {}
    anuncios_vistos = payload.get("anuncios_vistos") or payload.get("seen_ids") or []
    vistos = set()
    if isinstance(anuncios_vistos, (str, int)):
        anuncios_vistos = [anuncios_vistos]
    for item in anuncios_vistos or []:
        try:
            vistos.add(int(item))
        except (TypeError, ValueError):
            continue
    conn = get_db_connection()
    if not conn:
        app.logger.warning("announcements/check sem retorno: erro_consulta")
        return jsonify({
            "ok": False,
            "has_announcement": False,
            "motivo": "erro_consulta",
            "message": "Falha interna do servidor.",
        }), 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT *
                FROM anuncios_remotos
                WHERE status = 'ativo'
                ORDER BY prioridade DESC, id DESC
                """
            )
            candidatos = cursor.fetchall()
        if not candidatos:
            app.logger.info("announcements/check sem retorno: nenhum_anuncio_ativo")
            return jsonify({
                "ok": True,
                "has_announcement": False,
                "motivo": "nenhum_anuncio_ativo",
            })

        now = datetime.datetime.now()
        selected = None
        has_current = False
        has_target_match = False
        has_seen_once_block = False
        for anuncio in candidatos:
            if not announcement_period_matches(anuncio, now):
                continue
            has_current = True
            if not announcement_target_matches(conn, anuncio, payload):
                continue
            has_target_match = True
            if anuncio.get("exibir_uma_vez_por_instalacao") and anuncio["id"] in vistos:
                has_seen_once_block = True
                continue
            selected = anuncio
            break

        if not selected:
            if not has_current:
                motivo = "fora_do_periodo"
            elif not has_target_match:
                motivo = "target_nao_corresponde"
            elif has_seen_once_block:
                motivo = "ja_visto_exibir_uma_vez"
            else:
                motivo = "target_nao_corresponde"
            app.logger.info("announcements/check sem retorno: %s", motivo)
            return jsonify({
                "ok": True,
                "has_announcement": False,
                "motivo": motivo,
            })
        return jsonify({
            "ok": True,
            "has_announcement": True,
            "announcement": {
                "id": selected["id"],
                "titulo": selected["titulo"],
                "view_url": f"{announcement_base_url()}/announcements/view/{selected['id']}",
                "fechar_apos_segundos": selected["fechar_apos_segundos"],
                "largura": selected["largura"],
                "altura": selected["altura"],
                "sempre_no_topo": selected["sempre_no_topo"],
                "data_fim": selected["data_fim"].isoformat() if selected.get("data_fim") else None,
            }
        })
    except Exception:
        app.logger.warning("announcements/check sem retorno: erro_consulta")
        return jsonify({
            "ok": False,
            "has_announcement": False,
            "motivo": "erro_consulta",
            "message": "Falha interna do servidor.",
        }), 500
    finally:
        conn.close()


@app.route('/api/announcements/event', methods=['POST'])
@require_hmac_signature
def api_announcements_event():
    payload = request.get_json(silent=True) or {}
    anuncio_id = payload.get("announcement_id") or payload.get("anuncio_id")
    tipo_evento = normalize_choice(payload.get("tipo_evento") or payload.get("event"), ANNOUNCEMENT_EVENT_TYPES, "")
    if not anuncio_id or not tipo_evento:
        return jsonify({"ok": False, "message": "Evento invalido."}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "message": "Falha interna do servidor."}), 500
    try:
        if not fetch_announcement(conn, anuncio_id):
            return jsonify({"ok": False, "message": "Anuncio nao encontrado."}), 404
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO anuncio_eventos
                    (anuncio_id, tipo_evento, chave_licenca, hardware_id,
                     documento_loja, app_version, ip, user_agent)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (
                    anuncio_id,
                    tipo_evento,
                    payload.get("chave_licenca") or payload.get("chave"),
                    payload.get("hardware_id") or payload.get("hwid"),
                    payload.get("documento_loja") or payload.get("documento"),
                    payload.get("app_version"),
                    get_client_ip(),
                    request.headers.get("User-Agent"),
                ),
            )
        conn.commit()
        return jsonify({"ok": True})
    except Exception as exc:
        conn.rollback()
        return jsonify({"ok": False, "message": str(exc)}), 400
    finally:
        conn.close()

@app.route('/admin')
@app.route('/admin/gerenciar')
@login_required
def gerenciar_clientes():
    verificar_expiracoes_e_notificar()
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        termo_busca = request.args.get('busca', '').strip()
        filtro_vencimento = request.args.get('filtro_vencimento', 'todos')
        ordem = request.args.get('ordem', 'nome_asc')
        params = []
        query = """
            SELECT c.*, COUNT(l.id) as total_licencas, 
                   SUM(CASE WHEN l.status = 'ATIVA' THEN 1 ELSE 0 END) as licencas_ativas
            FROM clientes c
            LEFT JOIN licencas l ON c.id = l.cliente_id
            WHERE 1=1
        """
        if termo_busca:
            query += " AND (c.nome ILIKE %s OR c.documento LIKE %s OR c.email ILIKE %s)"
            params.extend([f'%{termo_busca}%', f'%{termo_busca}%', f'%{termo_busca}%'])
        if filtro_vencimento == 'proximo':
            query += " AND EXISTS (SELECT 1 FROM licencas l_sub WHERE l_sub.cliente_id = c.id AND l_sub.status = 'ATIVA' AND l_sub.data_expiracao BETWEEN NOW() AND NOW() + INTERVAL '30 days')"
        query += " GROUP BY c.id"
        if ordem == 'nome_asc': query += " ORDER BY c.nome ASC"
        elif ordem == 'nome_desc': query += " ORDER BY c.nome DESC"
        elif ordem == 'data_mod': query += " ORDER BY c.data_criacao DESC"
        cursor.execute(query, tuple(params))
        clientes = cursor.fetchall()
        
        cursor.execute("SELECT * FROM tabela_notificacoes WHERE lida = FALSE ORDER BY data_criacao DESC")
        cursor.execute(
            "SELECT COUNT(*) as total FROM trials WHERE (%s - data_inicio) < %s",
            (business_today(), TRIAL_DURATION_DAYS),
        )
        total_trials_ativos = cursor.fetchone()['total']

    conn.close()
    
    return render_template('aba_gerenciar.html', 
                           clientes=clientes, 
                           termo_busca=termo_busca, 
                           filtro_vencimento=filtro_vencimento, 
                           ordem=ordem,
                           total_trials_ativos=total_trials_ativos)

@app.route('/admin/trials')
@login_required
def listar_trials():
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco", 500
    filters = {
        "status": request.args.get("status", "").strip(),
        "cidade": request.args.get("cidade", "").strip(),
        "estado": request.args.get("estado", "").strip().upper()[:2],
        "busca": request.args.get("busca", "").strip(),
        "data_inicio": request.args.get("data_inicio", "").strip(),
        "data_fim": request.args.get("data_fim", "").strip(),
    }
    where = ["1=1"]
    params = []
    if filters["status"] in TRIAL_LEAD_STATUSES:
        where.append("status = %s")
        params.append(filters["status"])
    if filters["cidade"]:
        where.append("cidade ILIKE %s")
        params.append(f"%{filters['cidade']}%")
    if filters["estado"]:
        where.append("estado = %s")
        params.append(filters["estado"])
    if filters["busca"]:
        busca_doc = normalize_document(filters["busca"])
        where.append(
            """
            (
                nome_loja ILIKE %s OR razao_social ILIKE %s OR responsavel ILIKE %s
                OR email ILIKE %s OR telefone ILIKE %s OR whatsapp ILIKE %s
                OR documento = %s OR hardware_id ILIKE %s
            )
            """
        )
        params.extend([
            f"%{filters['busca']}%",
            f"%{filters['busca']}%",
            f"%{filters['busca']}%",
            f"%{filters['busca']}%",
            f"%{filters['busca']}%",
            f"%{busca_doc or filters['busca']}%",
            busca_doc,
            f"%{filters['busca']}%",
        ])
    start_date = parse_date_value(filters["data_inicio"])
    end_date = parse_date_value(filters["data_fim"])
    if start_date:
        where.append("primeiro_envio_em::date >= %s")
        params.append(start_date)
    if end_date:
        where.append("primeiro_envio_em::date <= %s")
        params.append(end_date)
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                f"""
                SELECT *
                FROM trials_leads
                WHERE {' AND '.join(where)}
                ORDER BY ultimo_envio_em DESC, primeiro_envio_em DESC
                LIMIT 500
                """,
                params,
            )
            leads = cursor.fetchall()
            cursor.execute("SELECT status, COUNT(*) AS total FROM trials_leads GROUP BY status")
            status_counts = {row["status"]: row["total"] for row in cursor.fetchall()}
    except Exception as e:
        print(f"Erro ao listar trials/leads: {e}")
        leads = []
        status_counts = {}
    finally:
        conn.close()

    for lead in leads:
        phone = normalize_document(lead.get("whatsapp") or lead.get("telefone"))
        message = (
            f"Ola, {lead.get('responsavel') or ''}. Aqui e do GestUpSystem. "
            f"Vi que voce instalou/testou o GestUpSystem Veiculos para a loja "
            f"{lead.get('nome_loja') or 'sua loja'}. Posso te ajudar na configuracao?"
        )
        lead["whatsapp_url"] = f"https://wa.me/55{phone}?text={quote_plus(message)}" if phone else None
    return render_template(
        "trials_list.html",
        leads=leads,
        filters=filters,
        statuses=sorted(TRIAL_LEAD_STATUSES),
        status_counts=status_counts,
    )
    
    trials_data = []
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM trials ORDER BY data_inicio DESC")
            trials = cursor.fetchall()
            
            hoje = business_today()
            
            for trial in trials:
                dias_passados = (hoje - trial['data_inicio']).days
                dias_restantes = TRIAL_DURATION_DAYS - dias_passados
                status = "ATIVO"
                if dias_restantes < 0:
                    status = "EXPIRADO"
                    dias_restantes = 0
                
                localizacao = trial.get('ip_origem', 'IP Não Registrado') 

                trials_data.append({
                    'id': trial['id'],
                    'hwid': trial['hwid'],
                    'data_inicio': trial['data_inicio'],
                    'dias_restantes': dias_restantes,
                    'status': status,
                    'localizacao': localizacao,
                    'nome': trial.get('nome'),
                    'email': trial.get('email'),
                    'whatsapp': trial.get('whatsapp')
                })
    except Exception as e:
        print(f"Erro ao listar trials: {e}")
    finally:
        conn.close()
    return render_template('aba_trials.html', trials=trials_data)


@app.route('/admin/trials/<int:lead_id>')
@login_required
def trial_detail(lead_id):
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM trials_leads WHERE id = %s", (lead_id,))
            lead = cursor.fetchone()
            if not lead:
                abort(404)
            contrato = None
            if lead.get("contrato_id"):
                cursor.execute("SELECT * FROM contratos_digitais WHERE id = %s", (lead["contrato_id"],))
                contrato = cursor.fetchone()
    finally:
        conn.close()

    phone = normalize_document(lead.get("whatsapp") or lead.get("telefone"))
    message = (
        f"Ola, {lead.get('responsavel') or ''}. Aqui e do GestUpSystem. "
        f"Vi que voce instalou/testou o GestUpSystem Veiculos para a loja "
        f"{lead.get('nome_loja') or 'sua loja'}. Posso te ajudar na configuracao?"
    )
    whatsapp_url = f"https://wa.me/55{phone}?text={quote_plus(message)}" if phone else None
    cadastrar_url = url_for(
        "cadastrar_cliente",
        nome=lead.get("razao_social") or lead.get("nome_loja") or "",
        documento=lead.get("documento") or "",
        email=lead.get("email") or "",
        telefone=lead.get("telefone") or lead.get("whatsapp") or "",
    )
    return render_template(
        "trial_detail.html",
        lead=lead,
        contrato=contrato,
        statuses=sorted(TRIAL_LEAD_STATUSES),
        whatsapp_url=whatsapp_url,
        cadastrar_url=cadastrar_url,
    )


@app.route('/admin/trials/<int:lead_id>/status', methods=['POST'])
@login_required
def trial_update_status(lead_id):
    status = normalize_trial_lead_status(request.form.get("status"))
    observacoes = request.form.get("observacoes", "").strip()
    conn = get_db_connection()
    if not conn: return redirect(url_for("listar_trials"))
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                UPDATE trials_leads
                SET status = %s, observacoes = %s
                WHERE id = %s
                """,
                (status, observacoes, lead_id),
            )
            conn.commit()
        flash("Status do lead atualizado.", "success")
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao atualizar status: {exc}", "danger")
    finally:
        conn.close()
    return redirect(url_for("trial_detail", lead_id=lead_id))


@app.route('/admin/notificacao/<int:notificacao_id>/ler_e_ir/<int:cliente_id>')
@login_required
def marcar_lida_e_redirecionar(notificacao_id, cliente_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    try:
        with conn.cursor() as cursor:
            cursor.execute("UPDATE tabela_notificacoes SET lida = TRUE WHERE id = %s", (notificacao_id,))
            conn.commit()
    finally:
        conn.close()
    return redirect(url_for('detalhe_cliente', cliente_id=cliente_id))

@app.route('/admin/cadastrar', methods=['GET', 'POST'])
@login_required
def cadastrar_cliente():
    prefill = {
        "nome": request.args.get("nome", ""),
        "documento": request.args.get("documento", ""),
        "email": request.args.get("email", ""),
        "telefone": request.args.get("telefone", ""),
    }
    if request.method == 'POST':
        nome = request.form['nome']
        tipo_documento = request.form['tipo_documento']
        documento = request.form['documento']
        email = request.form['email']
        telefone = request.form['telefone']
        conn = get_db_connection()
        try:
            with conn.cursor() as cursor:
                cursor.execute(
                    "INSERT INTO clientes (nome, tipo_documento, documento, email, telefone) VALUES (%s, %s, %s, %s, %s) RETURNING id",
                    (nome, tipo_documento, documento, email, telefone)
                )
                novo_id = cursor.fetchone()[0]
                conn.commit()
            flash(f'Cliente "{nome}" cadastrado com sucesso!', 'success')
            return redirect(url_for('detalhe_cliente', cliente_id=novo_id))
        except psycopg2.Error as e:
            conn.rollback()
            if e.pgcode == '23505': flash('Erro: Já existe um cliente com este CPF/CNPJ.', 'danger')
            else: flash(f'Erro ao salvar no banco de dados: {e}', 'danger')
        finally:
            if conn: conn.close()
    return render_template('aba_cadastrar.html', prefill=prefill)

@app.route('/admin/cliente/<int:cliente_id>', methods=['GET', 'POST'])
@login_required
def detalhe_cliente(cliente_id):
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    if request.method == 'POST':
        nome = request.form['nome']
        tipo_documento = request.form['tipo_documento']
        documento = request.form['documento']
        email = request.form['email']
        telefone = request.form['telefone']
        with conn.cursor() as cursor:
            cursor.execute("""
                UPDATE clientes SET nome = %s, tipo_documento = %s, documento = %s, email = %s, telefone = %s 
                WHERE id = %s
            """, (nome, tipo_documento, documento, email, telefone, cliente_id))
            conn.commit()
        flash('Cliente atualizado com sucesso!', 'success')
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute("SELECT * FROM clientes WHERE id = %s", (cliente_id,))
        cliente = cursor.fetchone()
        cursor.execute("SELECT * FROM licencas WHERE cliente_id = %s ORDER BY data_expiracao DESC", (cliente_id,))
        licencas = cursor.fetchall()
    conn.close()
    if not cliente: return redirect(url_for('gerenciar_clientes'))
    return render_template('detalhe_cliente.html', cliente=cliente, licencas=licencas)

@app.route('/admin/cliente/<int:cliente_id>/gerar_licenca', methods=['POST'])
@login_required
def gerar_licenca_cliente(cliente_id):
    plano = request.form.get('plano')
    valor_str = request.form.get('valor', '0').replace(',', '.')
    try:
        valor = float(valor_str)
    except ValueError:
        valor = 0.0

    hoje = business_today()
    data_expiracao = None
    if plano == 'MENSAL': data_expiracao = hoje + datetime.timedelta(days=30)
    elif plano == 'ANUAL': data_expiracao = hoje + datetime.timedelta(days=365)
    elif plano == 'VITALICIO': data_expiracao = None
    
    nova_chave = f"{plano[:3]}-{uuid.uuid4().hex.upper()[:12]}"
    conn = get_db_connection()
    with conn.cursor() as cursor:
        cursor.execute(
            "INSERT INTO licencas (cliente_id, chave_licenca, data_expiracao, plano, status, valor) VALUES (%s, %s, %s, %s, 'DISPONIVEL', %s)",
            (cliente_id, nova_chave, data_expiracao, plano, valor)
        )
        conn.commit()
    conn.close()
    flash(f'Licença {plano} gerada com sucesso! Valor: R$ {valor:.2f}', 'success')
    return redirect(url_for('detalhe_cliente', cliente_id=cliente_id))

@app.route('/admin/licenca/<int:licenca_id>/renovar')
@login_required
def renovar_licenca(licenca_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    cliente_id_redirect = None
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT plano, cliente_id FROM licencas WHERE id = %s", (licenca_id,))
            licenca = cursor.fetchone()
            if not licenca: return redirect(url_for('gerenciar_clientes'))
            
            cliente_id_redirect = licenca['cliente_id']
            plano = licenca['plano']
            hoje = business_today()
            data_expiracao = None
            if plano == 'MENSAL': data_expiracao = hoje + datetime.timedelta(days=30)
            elif plano == 'ANUAL': data_expiracao = hoje + datetime.timedelta(days=365)
            elif plano == 'VITALICIO': data_expiracao = None

            cursor.execute("UPDATE licencas SET data_expiracao = %s, status = 'ATIVA' WHERE id = %s", (data_expiracao, licenca_id))
            conn.commit()
            flash(f'Licença {plano} renovada com sucesso!', 'success')
            return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
    except Exception as e:
        if conn: conn.rollback()
        flash(f'Erro ao renovar: {e}', 'danger')
        return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect) if cliente_id_redirect else url_for('gerenciar_clientes'))
    finally:
        if conn: conn.close()

@app.route('/admin/licenca/<int:licenca_id>/agendar_renovacao')
@login_required
def agendar_renovacao_licenca(licenca_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    cliente_id_redirect = None
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT plano, cliente_id, data_expiracao FROM licencas WHERE id = %s", (licenca_id,))
            licenca = cursor.fetchone()
            if not licenca: return redirect(url_for('gerenciar_clientes'))
            cliente_id_redirect = licenca['cliente_id']
            if licenca['plano'] == 'VITALICIO': return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))

            plano = licenca['plano']
            data_base = licenca['data_expiracao']
            hoje = business_today()
            if data_base is None or data_base < hoje:
                data_base = hoje
            data_expiracao = None
            if plano == 'MENSAL': data_expiracao = data_base + datetime.timedelta(days=30)
            elif plano == 'ANUAL': data_expiracao = data_base + datetime.timedelta(days=365)
            
            cursor.execute("UPDATE licencas SET data_expiracao = %s, status = 'ATIVA' WHERE id = %s", (data_expiracao, licenca_id))
            conn.commit()
            flash(f'Renovação agendada!', 'success')
            return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
    except Exception as e:
        if conn: conn.rollback()
        return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
    finally:
        if conn: conn.close()

@app.route('/admin/licenca/<int:licenca_id>/editar_manual', methods=['POST'])
@login_required
def editar_licenca_manual(licenca_id):
    novo_plano = request.form.get('plano')
    nova_data_str = request.form.get('data_vencimento')
    valor_str = request.form.get('valor', '0').replace(',', '.')
    
    try:
        novo_valor = float(valor_str)
    except ValueError:
        novo_valor = 0.0
    
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    cliente_id_redirect = None
    
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT cliente_id, hardware_id FROM licencas WHERE id = %s", (licenca_id,))
            licenca_atual = cursor.fetchone()
            
            if licenca_atual:
                cliente_id_redirect = licenca_atual['cliente_id']
                tem_hwid = bool(licenca_atual['hardware_id'])
                
                nova_data = None
                if novo_plano != 'VITALICIO' and nova_data_str:
                    try:
                        nova_data = datetime.datetime.strptime(nova_data_str, '%Y-%m-%d').date()
                    except ValueError:
                        flash('Formato de data inválido.', 'danger')
                        return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
                novo_status = 'ATIVA' if tem_hwid else 'DISPONIVEL'
                
                cursor.execute("""
                    UPDATE licencas 
                    SET plano = %s, data_expiracao = %s, status = %s, valor = %s
                    WHERE id = %s
                """, (novo_plano, nova_data, novo_status, novo_valor, licenca_id))
                
                conn.commit()
                flash(f'Licença atualizada! Status definido como {novo_status}.', 'success')
            
    except Exception as e:
        if conn: conn.rollback()
        flash(f'Erro ao editar: {e}', 'danger')
    finally:
        if conn: conn.close()
        
    if cliente_id_redirect: return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
    return redirect(url_for('gerenciar_clientes'))

@app.route('/admin/licenca/<int:licenca_id>/mudar_status/<string:novo_status>')
@login_required
def mudar_status_licenca(licenca_id, novo_status):
    if novo_status not in ['ATIVA', 'INATIVA', 'DISPONIVEL']: return redirect(url_for('gerenciar_clientes'))
    conn = get_db_connection()
    with conn.cursor() as cursor:
        cursor.execute("UPDATE licencas SET status = %s WHERE id = %s RETURNING cliente_id", (novo_status, licenca_id))
        cliente_id = cursor.fetchone()[0]
        conn.commit()
    conn.close()
    return redirect(url_for('detalhe_cliente', cliente_id=cliente_id))

@app.route('/admin/licenca/<int:licenca_id>/resetar_hwid')
@login_required
def resetar_hwid(licenca_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    cliente_id_redirect = None
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT cliente_id FROM licencas WHERE id = %s", (licenca_id,))
            resultado = cursor.fetchone()
            if resultado: cliente_id_redirect = resultado[0]
            cursor.execute("UPDATE licencas SET hardware_id = NULL, status = 'DISPONIVEL' WHERE id = %s", (licenca_id,))
            conn.commit()
            flash('HWID resetado!', 'success')
    finally:
        conn.close()
    if cliente_id_redirect: return redirect(url_for('detalhe_cliente', cliente_id=cliente_id_redirect))
    return redirect(url_for('gerenciar_clientes'))

@app.route('/admin/licenca/<int:licenca_id>/apagar', methods=['POST'])
@login_required
def apagar_licenca(licenca_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    cliente_id = None
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT cliente_id FROM licencas WHERE id = %s", (licenca_id,))
            res = cursor.fetchone()
            if res: cliente_id = res[0]
            cursor.execute("DELETE FROM tabela_notificacoes WHERE licenca_id = %s", (licenca_id,))
            cursor.execute("DELETE FROM licencas WHERE id = %s", (licenca_id,))
            conn.commit()
            flash('Licença apagada.', 'warning')
    finally:
        conn.close()
    if cliente_id: return redirect(url_for('detalhe_cliente', cliente_id=cliente_id))
    return redirect(url_for('gerenciar_clientes'))

@app.route('/admin/cliente/<int:cliente_id>/apagar', methods=['POST'])
@login_required
def apagar_cliente(cliente_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for('gerenciar_clientes'))
    try:
        with conn.cursor() as cursor:
            cursor.execute("DELETE FROM clientes WHERE id = %s", (cliente_id,))
            conn.commit()
            flash('Cliente apagado.', 'warning')
    finally:
        conn.close()
    return redirect(url_for('gerenciar_clientes'))


@app.route('/api/contracts/upload', methods=['POST'])
@require_hmac_signature
def api_contract_upload():
    if 'contract_pdf' not in request.files:
        return jsonify({"ok": False, "message": "Arquivo contract_pdf e obrigatorio."}), 400
    metadata_raw = request.form.get("metadata")
    if not metadata_raw:
        return jsonify({"ok": False, "message": "Metadata JSON e obrigatorio."}), 400

    try:
        metadata = json.loads(metadata_raw)
    except json.JSONDecodeError:
        return jsonify({"ok": False, "message": "Metadata JSON invalido."}), 400

    confirmations = normalize_contract_confirmations(metadata.get("confirmacoes_json"))
    if metadata.get("contract_version") == CURRENT_CONTRACT_VERSION:
        if not contract_confirmations_complete(confirmations):
            return jsonify({
                "ok": False,
                "message": "Todas as seis confirmacoes obrigatorias devem estar marcadas.",
            }), 400
        if not str(metadata.get("texto_aceito_hash") or "").strip():
            return jsonify({
                "ok": False,
                "message": "Hash do texto aceito e obrigatorio.",
            }), 400
        if not str(metadata.get("assinatura_hash") or "").strip():
            return jsonify({
                "ok": False,
                "message": "Hash da assinatura e obrigatorio.",
            }), 400

    pdf_file = request.files["contract_pdf"]
    if not pdf_file.filename or not allowed_file(pdf_file.filename, {"pdf"}):
        return jsonify({"ok": False, "message": "Contrato deve ser PDF."}), 400

    signature_file = request.files.get("signature_image")
    if signature_file and signature_file.filename and not allowed_file(signature_file.filename, {"png", "jpg", "jpeg"}):
        return jsonify({"ok": False, "message": "Assinatura deve ser PNG, JPG ou JPEG."}), 400

    data_dir = ensure_storage_dirs()
    documento = normalize_document(metadata.get("loja_documento")) or "sem_documento"
    contract_version = safe_filename(metadata.get("contract_version") or "sem_versao")
    timestamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    unique_id = uuid.uuid4().hex[:10]
    pdf_filename = f"contrato_{documento}_{contract_version}_{timestamp}_{unique_id}.pdf"
    pdf_path = save_uploaded_file(pdf_file, data_dir / "contracts" / "pdf", pdf_filename)
    server_pdf_sha256 = file_sha256(pdf_path)

    assinatura_path = None
    if signature_file and signature_file.filename:
        extension = signature_file.filename.rsplit(".", 1)[1].lower()
        signature_filename = f"assinatura_{documento}_{contract_version}_{timestamp}_{unique_id}.{extension}"
        assinatura_path = save_uploaded_file(signature_file, data_dir / "contracts" / "signatures", signature_filename)

    observacoes = []
    metadata_hash = str(metadata.get("contrato_hash") or "").lower().strip()
    if metadata_hash and metadata_hash != server_pdf_sha256.lower():
        observacoes.append("Alerta: contrato_hash recebido nao confere com o SHA-256 calculado no servidor.")

    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "message": "Falha interna do servidor."}), 500

    try:
        store = ensure_store_registration(conn, metadata)
        metadata["store_uuid"] = store["store_uuid"]
        metadata["fly_store_id"] = store["fly_store_id"]
        metadata["confirmacoes_json"] = confirmations
        cliente_id, licenca_id = find_cliente_by_documento_or_license(
            conn,
            metadata.get("loja_documento"),
            metadata.get("chave_licenca"),
            metadata.get("hardware_id"),
        )
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO contratos_digitais (
                    cliente_id, licenca_id, loja_nome, loja_documento, loja_responsavel,
                    loja_telefone, loja_email, loja_endereco, app_version, contract_version,
                    aceite_data_hora, contrato_hash, assinatura_hash, pdf_path, assinatura_path,
                    dispositivo_nome, usuario_windows, ip_local, ip_publico, hardware_id,
                    chave_licenca, payload_json, observacoes, store_uuid, fly_store_id,
                    texto_aceito_hash, confirmacoes_json, autorizacao_divulgacao
                )
                VALUES (
                    %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                    %s, %s, %s, %s, %s
                )
                RETURNING id
                """,
                (
                    cliente_id,
                    licenca_id,
                    metadata.get("loja_nome"),
                    metadata.get("loja_documento"),
                    metadata.get("loja_responsavel"),
                    metadata.get("loja_telefone"),
                    metadata.get("loja_email"),
                    metadata.get("loja_endereco"),
                    metadata.get("app_version"),
                    metadata.get("contract_version"),
                    parse_datetime_value(metadata.get("aceite_data_hora")),
                    metadata.get("contrato_hash") or server_pdf_sha256,
                    metadata.get("assinatura_hash"),
                    str(pdf_path),
                    str(assinatura_path) if assinatura_path else None,
                    metadata.get("dispositivo_nome"),
                    metadata.get("usuario_windows"),
                    metadata.get("ip_local"),
                    metadata.get("ip_publico") or get_client_ip(),
                    metadata.get("hardware_id"),
                    metadata.get("chave_licenca"),
                    Json(metadata),
                    "\n".join(observacoes) if observacoes else None,
                    store["store_uuid"],
                    store["fly_store_id"],
                    metadata.get("texto_aceito_hash"),
                    Json(confirmations),
                    bool_from_db(metadata.get("autorizacao_divulgacao")),
                ),
            )
            contract_id = cursor.fetchone()[0]
            log_server_event(
                "contrato_recebido",
                "contratos_digitais",
                contract_id,
                "Contrato digital recebido pelo desktop",
                {"metadata": metadata, "server_pdf_sha256": server_pdf_sha256},
                conn=conn,
            )
            conn.commit()
        return jsonify({
            "ok": True,
            "contract_id": contract_id,
            "message": "Contrato recebido com sucesso",
            "server_pdf_sha256": server_pdf_sha256,
            "linked_cliente_id": cliente_id,
            "linked_licenca_id": licenca_id,
            "store_uuid": store["store_uuid"],
            "fly_store_id": store["fly_store_id"],
        })
    except Exception as exc:
        conn.rollback()
        app.logger.exception("Erro ao receber contrato digital")
        return jsonify({"ok": False, "message": f"Erro ao salvar contrato: {exc}"}), 500
    finally:
        conn.close()


@app.route('/api/contracts/status', methods=['POST'])
@require_hmac_signature
def api_contract_status():
    dados = request.get_json(silent=True) or {}
    documento = normalize_document(dados.get("loja_documento"))
    chave_licenca = dados.get("chave_licenca")
    hardware_id = dados.get("hardware_id")
    contract_version = dados.get("contract_version")
    store_uuid = str(dados.get("store_uuid") or "").strip()
    fly_store_id = parse_int_value(
        dados.get("fly_store_id"),
        default_value=0,
        minimum=0,
    )

    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "message": "Falha interna do servidor."}), 500

    try:
        identity_where = []
        params = []
        if store_uuid:
            try:
                store_uuid = str(uuid.UUID(store_uuid))
            except (ValueError, TypeError, AttributeError):
                return jsonify({"ok": False, "message": "store_uuid invalido."}), 400
            identity_where.append("store_uuid = %s")
            params.append(store_uuid)
        if fly_store_id and not store_uuid:
            identity_where.append("fly_store_id = %s")
            params.append(fly_store_id)
        if documento and not store_uuid and not fly_store_id:
            identity_where.append("regexp_replace(COALESCE(loja_documento, ''), '\\D', '', 'g') = %s")
            params.append(documento)
        if chave_licenca and not store_uuid and not fly_store_id:
            identity_where.append("chave_licenca = %s")
            params.append(chave_licenca)
        if hardware_id and not store_uuid and not fly_store_id:
            identity_where.append("hardware_id = %s")
            params.append(hardware_id)
        if not identity_where:
            return jsonify({
                "ok": False,
                "message": "Informe store_uuid, fly_store_id, documento, chave_licenca ou hardware_id.",
            }), 400
        where = ["(" + " OR ".join(identity_where) + ")"]
        if contract_version:
            where.append("contract_version = %s")
            params.append(contract_version)

        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                f"""
                SELECT id, data_recebimento, contract_version, app_version,
                       store_uuid, fly_store_id, texto_aceito_hash,
                       confirmacoes_json, assinatura_hash, contrato_hash
                FROM contratos_digitais
                WHERE {' AND '.join(where)}
                ORDER BY data_recebimento DESC
                LIMIT 1
                """,
                params,
            )
            contrato = cursor.fetchone()

        complete = bool(
            contrato
            and contrato.get("contract_version") == (contract_version or CURRENT_CONTRACT_VERSION)
            and contract_confirmations_complete(contrato.get("confirmacoes_json"))
            and contrato.get("texto_aceito_hash")
            and contrato.get("assinatura_hash")
            and contrato.get("contrato_hash")
        )

        return jsonify({
            "ok": True,
            "exists": complete,
            "record_found": bool(contrato),
            "contract_id": contrato["id"] if contrato else None,
            "received_at": contrato["data_recebimento"].isoformat() if contrato else None,
            "contract_version": contrato["contract_version"] if contrato else contract_version,
            "app_version": contrato["app_version"] if contrato else None,
            "store_uuid": str(contrato["store_uuid"]) if contrato and contrato.get("store_uuid") else store_uuid,
            "fly_store_id": contrato["fly_store_id"] if contrato else (fly_store_id or None),
            "confirmations_complete": (
                contract_confirmations_complete(contrato.get("confirmacoes_json"))
                if contrato else False
            ),
        })
    finally:
        conn.close()


@app.route('/api/trials/register', methods=['POST'])
@require_hmac_signature
def api_trials_register():
    payload = request.get_json(silent=True) or {}
    documento = normalize_document(payload.get("documento") or payload.get("loja_documento"))
    hardware_id = str(payload.get("hardware_id") or "").strip()
    if not documento and not hardware_id:
        return jsonify({"ok": False, "message": "Informe documento ou hardware_id."}), 400
    ensure_database_ready()

    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "message": "Falha interna do servidor."}), 500

    try:
        store = ensure_store_registration(conn, payload)
        payload["store_uuid"] = store["store_uuid"]
        payload["fly_store_id"] = store["fly_store_id"]
        contrato = None
        contrato_hash = str(payload.get("contrato_hash") or "").strip()
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT id, contrato_hash
                FROM contratos_digitais
                WHERE store_uuid = %s
                ORDER BY data_recebimento DESC
                LIMIT 1
                """,
                (store["store_uuid"],),
            )
            contrato = cursor.fetchone()
            if not contrato and contrato_hash:
                cursor.execute(
                    """
                    SELECT id, contrato_hash
                    FROM contratos_digitais
                    WHERE contrato_hash = %s OR assinatura_hash = %s
                    ORDER BY data_recebimento DESC
                    LIMIT 1
                    """,
                    (contrato_hash, contrato_hash),
                )
                contrato = cursor.fetchone()
            if not contrato and hardware_id:
                cursor.execute(
                    """
                    SELECT id, contrato_hash
                    FROM contratos_digitais
                    WHERE hardware_id = %s
                    ORDER BY data_recebimento DESC
                    LIMIT 1
                    """,
                    (hardware_id,),
                )
                contrato = cursor.fetchone()
            if not contrato and documento:
                cursor.execute(
                    """
                    SELECT id, contrato_hash
                    FROM contratos_digitais
                    WHERE regexp_replace(COALESCE(loja_documento, ''), '\\D', '', 'g') = %s
                    ORDER BY data_recebimento DESC
                    LIMIT 1
                    """,
                    (documento,),
                )
                contrato = cursor.fetchone()

            lead = None
            cursor.execute(
                "SELECT id FROM trials_leads WHERE store_uuid = %s ORDER BY id LIMIT 1",
                (store["store_uuid"],),
            )
            lead = cursor.fetchone()
            if not lead and hardware_id:
                cursor.execute(
                    "SELECT id FROM trials_leads WHERE hardware_id = %s ORDER BY id LIMIT 1",
                    (hardware_id,),
                )
                lead = cursor.fetchone()
            if not lead and documento:
                cursor.execute(
                    "SELECT id FROM trials_leads WHERE documento = %s ORDER BY id LIMIT 1",
                    (documento,),
                )
                lead = cursor.fetchone()

            contrato_id = contrato["id"] if contrato else None
            contrato_hash_final = contrato_hash or ((contrato or {}).get("contrato_hash") if contrato else None)
            aceite_contrato = bool_from_db(payload.get("aceite_contrato")) or bool(contrato_id)
            values = (
                payload.get("nome_loja") or payload.get("loja_nome"),
                payload.get("razao_social"),
                documento or None,
                payload.get("responsavel") or payload.get("loja_responsavel"),
                payload.get("telefone") or payload.get("loja_telefone"),
                normalize_document(payload.get("whatsapp")),
                payload.get("email") or payload.get("loja_email"),
                payload.get("endereco") or payload.get("loja_endereco"),
                payload.get("cidade"),
                str(payload.get("estado") or "").strip().upper()[:2] or None,
                normalize_document(payload.get("cep")),
                payload.get("app_version"),
                payload.get("contract_version"),
                aceite_contrato,
                contrato_id,
                contrato_hash_final,
                hardware_id or None,
                payload.get("chave_licenca"),
                payload.get("dispositivo_nome"),
                payload.get("usuario_windows"),
                payload.get("ip_local"),
                get_client_ip(),
                payload.get("origem") or "desktop_primeira_instalacao",
                payload.get("observacoes"),
                store["store_uuid"],
                store["fly_store_id"],
            )

            if lead:
                cursor.execute(
                    """
                    UPDATE trials_leads
                    SET nome_loja=%s, razao_social=%s, documento=%s, responsavel=%s,
                        telefone=%s, whatsapp=%s, email=%s, endereco=%s, cidade=%s,
                        estado=%s, cep=%s, app_version=%s, contract_version=%s,
                        aceite_contrato = COALESCE(aceite_contrato, FALSE) OR %s,
                        contrato_id = COALESCE(%s, contrato_id),
                        contrato_hash = COALESCE(%s, contrato_hash),
                        hardware_id = COALESCE(%s, hardware_id),
                        chave_licenca=%s, dispositivo_nome=%s, usuario_windows=%s,
                        ip_local=%s, ip_publico=%s, origem=%s,
                        observacoes = COALESCE(%s, observacoes),
                        store_uuid=%s, fly_store_id=%s,
                        ultimo_envio_em=NOW()
                    WHERE id = %s
                    RETURNING id
                    """,
                    values + (lead["id"],),
                )
            else:
                cursor.execute(
                    """
                    INSERT INTO trials_leads (
                        nome_loja, razao_social, documento, responsavel, telefone, whatsapp,
                        email, endereco, cidade, estado, cep, app_version, contract_version,
                        aceite_contrato, contrato_id, contrato_hash, hardware_id, chave_licenca,
                        dispositivo_nome, usuario_windows, ip_local, ip_publico, origem,
                        observacoes, store_uuid, fly_store_id
                    )
                    VALUES (
                        %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                        %s, %s, %s, %s, %s, %s, %s, %s, %s, %s
                    )
                    RETURNING id
                    """,
                    values,
                )
            lead_id = cursor.fetchone()["id"]
            log_server_event(
                "trial_lead_registrado",
                "trials_leads",
                lead_id,
                "Trial/lead registrado pela primeira instalacao",
                {"documento": documento, "hardware_id": hardware_id, "contrato_id": contrato_id},
                conn=conn,
            )
        conn.commit()
        return jsonify({
            "ok": True,
            "lead_id": lead_id,
            "store_uuid": store["store_uuid"],
            "fly_store_id": store["fly_store_id"],
            "store_id": store["fly_store_id"],
            "message": "Loja/trial registrado com sucesso",
        })
    except Exception:
        conn.rollback()
        app.logger.exception("Erro ao registrar trial/lead")
        return jsonify({"ok": False, "message": "Erro ao registrar trial."}), 500
    finally:
        conn.close()


@app.route("/catalogo-media/<path:relative_path>")
def catalog_media(relative_path):
    abort(404)


@app.route('/api/catalog/config', methods=['GET', 'POST'])
def api_catalog_config():
    return disabled_catalog_api_response()


@app.route('/api/catalog/status', methods=['GET', 'POST'])
def api_catalog_status():
    return disabled_catalog_api_response()


@app.route('/api/catalog/vehicles/upsert', methods=['GET', 'POST'])
def api_catalog_vehicle_upsert():
    return disabled_catalog_api_response()


def update_catalog_vehicle_status(payload, status):
    conn = get_db_connection()
    if not conn:
        return jsonify({"ok": False, "message": "Banco indisponivel."}), 500
    try:
        cliente, licenca = find_catalog_identity(conn, payload, require_active_license=False)
        catalogo = get_catalog_by_license(conn, licenca.get("id"), cliente.get("id"))
        if not catalogo:
            return jsonify({"ok": True, "message": "Catalogo nao configurado."})
        veiculo_local_id = str(payload.get("veiculo_local_id") or "").strip()
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                "SELECT id FROM catalogo_veiculos WHERE catalogo_id=%s AND veiculo_local_id=%s LIMIT 1",
                (catalogo["id"], veiculo_local_id),
            )
            veiculo = cursor.fetchone()
            if veiculo:
                if status == "vendido":
                    cursor.execute(
                        "UPDATE catalogo_veiculos SET status='vendido', vendido_em=NOW(), atualizado_em=NOW() WHERE id=%s",
                        (veiculo["id"],),
                    )
                else:
                    cursor.execute(
                        "UPDATE catalogo_veiculos SET status=%s, atualizado_em=NOW() WHERE id=%s",
                        (status, veiculo["id"]),
                    )
        conn.commit()
        return jsonify({"ok": True, "status": status})
    except Exception as exc:
        conn.rollback()
        return jsonify({"ok": False, "message": str(exc)}), 400
    finally:
        conn.close()


@app.route('/api/catalog/vehicles/remove', methods=['GET', 'POST'])
def api_catalog_vehicle_remove():
    return disabled_catalog_api_response()


@app.route('/api/catalog/vehicles/sold', methods=['GET', 'POST'])
def api_catalog_vehicle_sold():
    return disabled_catalog_api_response()


@app.route('/api/catalog/stats', methods=['GET', 'POST'])
def api_catalog_stats():
    return disabled_catalog_api_response()


@app.route('/api/catalog/share-card', methods=['GET', 'POST'])
def api_catalog_share_card():
    return disabled_catalog_api_response()


def load_public_catalog(slug):
    conn = get_db_connection()
    if not conn:
        return None, None, [], {}
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM catalogos WHERE slug = %s LIMIT 1", (slug,))
            catalogo = cursor.fetchone()
            if not catalogo:
                return None, None, [], {}
            licenca = get_catalog_license(conn, catalogo)
            cursor.execute(
                """
                SELECT v.*,
                       COALESCE(json_agg(
                           json_build_object(
                               'url', %s || '/catalogo-media/' || f.caminho_arquivo,
                               'thumb', %s || '/catalogo-media/' || COALESCE(f.caminho_thumb, f.caminho_arquivo),
                               'ordem', f.ordem
                           )
                           ORDER BY f.ordem, f.id
                       ) FILTER (WHERE f.id IS NOT NULL), '[]') AS fotos
                FROM catalogo_veiculos v
                LEFT JOIN catalogo_fotos f ON f.veiculo_id = v.id
                WHERE v.catalogo_id = %s AND v.status = 'disponivel'
                GROUP BY v.id
                ORDER BY v.destaque DESC, v.ordem ASC, v.publicado_em DESC
                """,
                (CATALOG_PUBLIC_BASE_URL.rstrip("/"), CATALOG_PUBLIC_BASE_URL.rstrip("/"), catalogo["id"]),
            )
            vehicles = cursor.fetchall()
        stats = get_catalog_stats(catalogo["id"])
        return catalogo, licenca, vehicles, stats
    finally:
        conn.close()


@app.route('/catalogo/<slug>')
@app.route('/vitrine/<slug>')
def public_catalog(slug):
    return disabled_catalog_page_response()


@app.route('/catalogo/<slug>/veiculo/<int:veiculo_id>')
@app.route('/vitrine/<slug>/veiculo/<int:veiculo_id>')
def public_catalog_vehicle(slug, veiculo_id):
    return disabled_catalog_page_response()


@app.route('/catalogo/<slug>/whatsapp')
@app.route('/vitrine/<slug>/whatsapp')
def public_catalog_whatsapp(slug):
    return disabled_catalog_page_response()


@app.route('/catalogo/<slug>/veiculo/<int:veiculo_id>/whatsapp')
@app.route('/vitrine/<slug>/veiculo/<int:veiculo_id>/whatsapp')
def public_catalog_vehicle_whatsapp(slug, veiculo_id):
    return disabled_catalog_page_response()


@app.route('/admin/catalogs')
@login_required
def admin_catalogs():
    flash(CATALOG_MODULE_DISABLED_MESSAGE, "warning")
    return redirect(url_for("dashboard"))


@app.route('/admin/catalogs/<int:catalogo_id>')
@login_required
def admin_catalog_detail(catalogo_id):
    flash(CATALOG_MODULE_DISABLED_MESSAGE, "warning")
    return redirect(url_for("dashboard"))


@app.route('/admin/catalogs/<int:catalogo_id>/update-plan', methods=['GET', 'POST'])
@login_required
def admin_catalog_update_plan(catalogo_id):
    flash(CATALOG_MODULE_DISABLED_MESSAGE, "warning")
    return redirect(url_for("dashboard"))


@app.route('/admin/catalogs/<int:catalogo_id>/toggle-online', methods=['GET', 'POST'])
@login_required
def admin_catalog_toggle_online(catalogo_id):
    flash(CATALOG_MODULE_DISABLED_MESSAGE, "warning")
    return redirect(url_for("dashboard"))


@app.route('/admin/catalogs/<int:catalogo_id>/payment-status', methods=['GET', 'POST'])
@login_required
def admin_catalog_payment_status(catalogo_id):
    flash(CATALOG_MODULE_DISABLED_MESSAGE, "warning")
    return redirect(url_for("dashboard"))


@app.route('/admin/contracts')
@login_required
def admin_contracts():
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    filters = {
        "loja": request.args.get("loja", "").strip(),
        "documento": request.args.get("documento", "").strip(),
        "versao": request.args.get("versao", "").strip(),
        "data_inicio": request.args.get("data_inicio", "").strip(),
        "data_fim": request.args.get("data_fim", "").strip(),
    }
    where = ["1=1"]
    params = []
    if filters["loja"]:
        where.append("cd.loja_nome ILIKE %s")
        params.append(f"%{filters['loja']}%")
    if filters["documento"]:
        where.append("regexp_replace(COALESCE(cd.loja_documento, ''), '\\D', '', 'g') = %s")
        params.append(normalize_document(filters["documento"]))
    if filters["versao"]:
        where.append("cd.contract_version ILIKE %s")
        params.append(f"%{filters['versao']}%")
    start_date = parse_date_value(filters["data_inicio"])
    end_date = parse_date_value(filters["data_fim"])
    if start_date:
        where.append("cd.data_recebimento::date >= %s")
        params.append(start_date)
    if end_date:
        where.append("cd.data_recebimento::date <= %s")
        params.append(end_date)

    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                f"""
                SELECT cd.*, c.nome AS cliente_nome, l.chave_licenca AS licenca_chave
                FROM contratos_digitais cd
                LEFT JOIN clientes c ON c.id = cd.cliente_id
                LEFT JOIN licencas l ON l.id = cd.licenca_id
                WHERE {' AND '.join(where)}
                ORDER BY cd.data_recebimento DESC
                LIMIT 300
                """,
                params,
            )
            contratos = cursor.fetchall()
        return render_template("contracts_list.html", contratos=contratos, filters=filters)
    finally:
        conn.close()


@app.route('/admin/contracts/<int:contract_id>')
@login_required
def admin_contract_detail(contract_id):
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT cd.*, c.nome AS cliente_nome, l.chave_licenca AS licenca_chave
                FROM contratos_digitais cd
                LEFT JOIN clientes c ON c.id = cd.cliente_id
                LEFT JOIN licencas l ON l.id = cd.licenca_id
                WHERE cd.id = %s
                """,
                (contract_id,),
            )
            contrato = cursor.fetchone()
            if not contrato:
                abort(404)
            cursor.execute("SELECT id, nome, documento FROM clientes ORDER BY nome")
            clientes = cursor.fetchall()
            cursor.execute(
                """
                SELECT l.id, l.chave_licenca, c.nome AS cliente_nome
                FROM licencas l
                JOIN clientes c ON c.id = l.cliente_id
                ORDER BY c.nome, l.chave_licenca
                """
            )
            licencas = cursor.fetchall()
        return render_template("contract_detail.html", contrato=contrato, clientes=clientes, licencas=licencas)
    finally:
        conn.close()


def resolve_contract_file_path(stored_path, file_field):
    if not stored_path:
        return None
    file_path = Path(stored_path)
    contracts_root = ensure_storage_dirs() / "contracts"
    if not file_path.exists():
        folder = "pdf" if file_field == "pdf_path" else "signatures"
        restored_candidate = contracts_root / folder / file_path.name
        if restored_candidate.exists():
            file_path = restored_candidate
    if not file_path.exists() or not is_safe_child_path(contracts_root, file_path):
        return None
    return file_path


def send_contract_file(contract_id, file_field):
    conn = get_db_connection()
    if not conn: abort(500)
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(sql.SQL("SELECT {} FROM contratos_digitais WHERE id = %s").format(sql.Identifier(file_field)), (contract_id,))
            row = cursor.fetchone()
        if not row or not row[file_field]:
            abort(404)
        file_path = resolve_contract_file_path(row[file_field], file_field)
        if not file_path:
            abort(404)
        return send_file(file_path, as_attachment=True, download_name=file_path.name)
    finally:
        conn.close()


@app.route('/admin/contracts/<int:contract_id>/download')
@login_required
def admin_contract_download(contract_id):
    return send_contract_file(contract_id, "pdf_path")


@app.route('/admin/contracts/<int:contract_id>/signature')
@login_required
def admin_contract_signature(contract_id):
    return send_contract_file(contract_id, "assinatura_path")


@app.route('/admin/contracts/<int:contract_id>/link', methods=['POST'])
@login_required
def admin_contract_link(contract_id):
    cliente_id = request.form.get("cliente_id") or None
    licenca_id = request.form.get("licenca_id") or None
    conn = get_db_connection()
    if not conn: return redirect(url_for("admin_contract_detail", contract_id=contract_id))
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "UPDATE contratos_digitais SET cliente_id = %s, licenca_id = %s WHERE id = %s",
                (cliente_id, licenca_id, contract_id),
            )
            log_server_event(
                "contrato_vinculado",
                "contratos_digitais",
                contract_id,
                "Contrato vinculado manualmente",
                {"cliente_id": cliente_id, "licenca_id": licenca_id},
                conn=conn,
            )
            conn.commit()
        flash("Contrato vinculado com sucesso.", "success")
    except Exception as exc:
        conn.rollback()
        flash(f"Erro ao vincular contrato: {exc}", "danger")
    finally:
        conn.close()
    return redirect(url_for("admin_contract_detail", contract_id=contract_id))


@app.route('/admin/contracts/<int:contract_id>/delete', methods=['POST'])
@login_required
def admin_contract_delete(contract_id):
    session['current_product'] = 'vehicles'
    conn = get_db_connection()
    if not conn:
        flash("Banco de dados indisponivel.", "danger")
        return redirect(url_for("admin_contracts"))
    contract = None
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                """
                SELECT id, loja_nome, loja_documento, pdf_path, assinatura_path
                FROM contratos_digitais
                WHERE id=%s
                """,
                (contract_id,),
            )
            contract = cursor.fetchone()
            if not contract:
                flash("Contrato nao encontrado.", "warning")
                return redirect(url_for("admin_contracts"))
            cursor.execute(
                "UPDATE trials_leads SET contrato_id=NULL WHERE contrato_id=%s",
                (contract_id,),
            )
            log_server_event(
                "contrato_excluido",
                "contratos_digitais",
                contract_id,
                "Contrato digital removido pelo administrador",
                {
                    "loja_nome": contract.get("loja_nome"),
                    "loja_documento": contract.get("loja_documento"),
                },
                conn=conn,
            )
            cursor.execute(
                "DELETE FROM contratos_digitais WHERE id=%s",
                (contract_id,),
            )
        conn.commit()

        for field in ("pdf_path", "assinatura_path"):
            file_path = resolve_contract_file_path(contract.get(field), field)
            if file_path:
                try:
                    file_path.unlink()
                except OSError:
                    app.logger.warning(
                        "Nao foi possivel remover arquivo do contrato: %s",
                        file_path,
                    )
        flash(f"Contrato #{contract_id} apagado.", "warning")
    except Exception as exc:
        conn.rollback()
        app.logger.exception("Erro ao excluir contrato")
        flash(f"Erro ao apagar contrato: {exc}", "danger")
    finally:
        conn.close()
    return redirect(url_for("admin_contracts"))


@app.route('/admin/finance')
@login_required
def admin_finance():
    periodo = request.args.get("periodo", "mes_atual")
    start = parse_date_value(request.args.get("data_inicio"))
    end = parse_date_value(request.args.get("data_fim"))
    summary = get_financial_summary(periodo, start, end)
    start, end = summary["periodo_inicio"], summary["periodo_fim"]
    monthly_rows = get_monthly_financial_rows(6 if periodo != "ultimos_3_meses" else 3)
    categories = get_expenses_by_category(start, end)

    latest_payments = []
    latest_expenses = []
    conn = get_db_connection()
    if conn:
        try:
            with conn.cursor(cursor_factory=RealDictCursor) as cursor:
                if table_exists(conn, "pagamentos_servidor"):
                    cursor.execute(
                        """
                        SELECT p.*, c.nome AS cliente_nome
                        FROM pagamentos_servidor p
                        LEFT JOIN clientes c ON c.id = p.cliente_id
                        ORDER BY p.data_pagamento DESC, p.id DESC
                        LIMIT 10
                        """
                    )
                    latest_payments = cursor.fetchall()
                if table_exists(conn, "gastos_servidor"):
                    cursor.execute("SELECT * FROM gastos_servidor ORDER BY data_gasto DESC, id DESC LIMIT 10")
                    latest_expenses = cursor.fetchall()
        finally:
            conn.close()

    return render_template(
        "finance_dashboard.html",
        summary=summary,
        monthly_rows=monthly_rows,
        categories=categories,
        latest_payments=latest_payments,
        latest_expenses=latest_expenses,
        periodo=periodo,
    )


@app.route('/admin/expenses')
@login_required
def admin_expenses():
    hoje = business_today()
    start = parse_date_value(request.args.get("data_inicio"), hoje.replace(day=1))
    end = parse_date_value(request.args.get("data_fim"), hoje)
    categoria = request.args.get("categoria", "").strip()
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    try:
        where = ["data_gasto BETWEEN %s AND %s"]
        params = [start, end]
        if categoria:
            where.append("categoria = %s")
            params.append(categoria)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                f"SELECT * FROM gastos_servidor WHERE {' AND '.join(where)} ORDER BY data_gasto DESC, id DESC",
                params,
            )
            expenses = cursor.fetchall()
            cursor.execute(
                f"SELECT COALESCE(SUM(valor), 0) AS total FROM gastos_servidor WHERE {' AND '.join(where)}",
                params,
            )
            total = cursor.fetchone()["total"] or 0
            cursor.execute(
                """
                SELECT COALESCE(categoria, 'Outros') AS categoria, COALESCE(SUM(valor), 0) AS total
                FROM gastos_servidor
                WHERE data_gasto BETWEEN %s AND %s
                GROUP BY COALESCE(categoria, 'Outros')
                ORDER BY total DESC
                """,
                (start, end),
            )
            totals_by_category = cursor.fetchall()
            cursor.execute("SELECT DISTINCT categoria FROM gastos_servidor WHERE categoria IS NOT NULL ORDER BY categoria")
            existing_categories = [row["categoria"] for row in cursor.fetchall()]
        suggested = ["Fly.io / servidor", "dominio", "marketing", "internet", "suporte", "desenvolvimento", "impostos", "ferramentas", "outros"]
        categories = sorted(set(suggested + existing_categories))
        return render_template(
            "expenses_list.html",
            expenses=expenses,
            total=total,
            totals_by_category=totals_by_category,
            categories=categories,
            filters={"data_inicio": start, "data_fim": end, "categoria": categoria},
        )
    finally:
        conn.close()


@app.route('/admin/expenses/new', methods=['GET', 'POST'])
@login_required
def admin_expense_new():
    return handle_expense_form()


@app.route('/admin/expenses/<int:expense_id>/edit', methods=['GET', 'POST'])
@login_required
def admin_expense_edit(expense_id):
    return handle_expense_form(expense_id)


def handle_expense_form(expense_id=None):
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    expense = None
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            if expense_id:
                cursor.execute("SELECT * FROM gastos_servidor WHERE id = %s", (expense_id,))
                expense = cursor.fetchone()
                if not expense:
                    abort(404)
            if request.method == "POST":
                try:
                    valor = parse_money_value(request.form.get("valor"))
                    data_gasto = parse_date_value(request.form.get("data_gasto"))
                    if not data_gasto:
                        raise ValueError("Data invalida")
                    fields = (
                        request.form.get("descricao", "").strip(),
                        request.form.get("categoria", "").strip(),
                        valor,
                        data_gasto,
                        bool(request.form.get("recorrente")),
                        request.form.get("frequencia", "").strip(),
                        request.form.get("observacoes", "").strip(),
                    )
                    if not fields[0]:
                        raise ValueError("Descricao e obrigatoria")
                except ValueError as exc:
                    flash(str(exc), "danger")
                    return render_template("expense_form.html", expense=expense, categorias_expense=suggested_expense_categories())

                if expense_id:
                    cursor.execute(
                        """
                        UPDATE gastos_servidor
                        SET descricao=%s, categoria=%s, valor=%s, data_gasto=%s, recorrente=%s,
                            frequencia=%s, observacoes=%s, atualizado_em=NOW()
                        WHERE id=%s
                        """,
                        fields + (expense_id,),
                    )
                    message = "Gasto atualizado com sucesso."
                else:
                    cursor.execute(
                        """
                        INSERT INTO gastos_servidor
                            (descricao, categoria, valor, data_gasto, recorrente, frequencia, observacoes)
                        VALUES (%s, %s, %s, %s, %s, %s, %s)
                        """,
                        fields,
                    )
                    message = "Gasto cadastrado com sucesso."
                conn.commit()
                flash(message, "success")
                return redirect(url_for("admin_expenses"))
        return render_template("expense_form.html", expense=expense, categorias_expense=suggested_expense_categories())
    except Exception:
        if request.method == "POST":
            conn.rollback()
        raise
    finally:
        conn.close()


def suggested_expense_categories():
    return ["Fly.io / servidor", "dominio", "marketing", "internet", "suporte", "desenvolvimento", "impostos", "ferramentas", "outros"]


@app.route('/admin/expenses/<int:expense_id>/delete', methods=['POST'])
@login_required
def admin_expense_delete(expense_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for("admin_expenses"))
    try:
        with conn.cursor() as cursor:
            cursor.execute("DELETE FROM gastos_servidor WHERE id = %s", (expense_id,))
            conn.commit()
        flash("Gasto excluido.", "warning")
    finally:
        conn.close()
    return redirect(url_for("admin_expenses"))


@app.route('/admin/payments')
@login_required
def admin_payments():
    hoje = business_today()
    start = parse_date_value(request.args.get("data_inicio"), hoje.replace(day=1))
    end = parse_date_value(request.args.get("data_fim"), hoje)
    status = request.args.get("status", "").strip()
    cliente_id = request.args.get("cliente_id", "").strip()
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    try:
        where = ["p.data_pagamento BETWEEN %s AND %s"]
        params = [start, end]
        if status:
            where.append("p.status = %s")
            params.append(status)
        if cliente_id:
            where.append("p.cliente_id = %s")
            params.append(cliente_id)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                f"""
                SELECT p.*, c.nome AS cliente_nome, l.chave_licenca
                FROM pagamentos_servidor p
                LEFT JOIN clientes c ON c.id = p.cliente_id
                LEFT JOIN licencas l ON l.id = p.licenca_id
                WHERE {' AND '.join(where)}
                ORDER BY p.data_pagamento DESC, p.id DESC
                """,
                params,
            )
            payments = cursor.fetchall()
            cursor.execute(
                f"SELECT COALESCE(SUM(p.valor), 0) AS total FROM pagamentos_servidor p WHERE {' AND '.join(where)}",
                params,
            )
            total = cursor.fetchone()["total"] or 0
            cursor.execute("SELECT id, nome FROM clientes ORDER BY nome")
            clientes = cursor.fetchall()
        return render_template(
            "payments_list.html",
            payments=payments,
            total=total,
            clientes=clientes,
            filters={"data_inicio": start, "data_fim": end, "status": status, "cliente_id": cliente_id},
        )
    finally:
        conn.close()


@app.route('/admin/payments/new', methods=['GET', 'POST'])
@login_required
def admin_payment_new():
    return handle_payment_form()


@app.route('/admin/payments/<int:payment_id>/edit', methods=['GET', 'POST'])
@login_required
def admin_payment_edit(payment_id):
    return handle_payment_form(payment_id)


def handle_payment_form(payment_id=None):
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    payment = None
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            if payment_id:
                cursor.execute("SELECT * FROM pagamentos_servidor WHERE id = %s", (payment_id,))
                payment = cursor.fetchone()
                if not payment:
                    abort(404)
            cursor.execute("SELECT id, nome FROM clientes ORDER BY nome")
            clientes = cursor.fetchall()
            cursor.execute(
                """
                SELECT l.id, l.chave_licenca, c.nome AS cliente_nome
                FROM licencas l
                JOIN clientes c ON c.id = l.cliente_id
                ORDER BY c.nome, l.chave_licenca
                """
            )
            licencas = cursor.fetchall()
            if request.method == "POST":
                try:
                    valor = parse_money_value(request.form.get("valor"))
                    data_pagamento = parse_date_value(request.form.get("data_pagamento"))
                    if not data_pagamento:
                        raise ValueError("Data invalida")
                    fields = (
                        request.form.get("cliente_id") or None,
                        request.form.get("licenca_id") or None,
                        request.form.get("descricao", "").strip(),
                        valor,
                        data_pagamento,
                        request.form.get("metodo", "").strip(),
                        request.form.get("status", "pago").strip() or "pago",
                        request.form.get("referencia_externa", "").strip(),
                        request.form.get("observacoes", "").strip(),
                    )
                except ValueError as exc:
                    flash(str(exc), "danger")
                    return render_template("payment_form.html", payment=payment, clientes=clientes, licencas=licencas)

                if payment_id:
                    cursor.execute(
                        """
                        UPDATE pagamentos_servidor
                        SET cliente_id=%s, licenca_id=%s, descricao=%s, valor=%s, data_pagamento=%s,
                            metodo=%s, status=%s, referencia_externa=%s, observacoes=%s, atualizado_em=NOW()
                        WHERE id=%s
                        """,
                        fields + (payment_id,),
                    )
                    message = "Pagamento atualizado com sucesso."
                else:
                    cursor.execute(
                        """
                        INSERT INTO pagamentos_servidor
                            (cliente_id, licenca_id, descricao, valor, data_pagamento, metodo, status, referencia_externa, observacoes)
                        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
                        """,
                        fields,
                    )
                    message = "Pagamento cadastrado com sucesso."
                sync_catalog_payment_status_from_license(conn, fields[1], fields[6])
                conn.commit()
                flash(message, "success")
                return redirect(url_for("admin_payments"))
        return render_template("payment_form.html", payment=payment, clientes=clientes, licencas=licencas)
    except Exception:
        if request.method == "POST":
            conn.rollback()
        raise
    finally:
        conn.close()


@app.route('/admin/payments/<int:payment_id>/delete', methods=['POST'])
@login_required
def admin_payment_delete(payment_id):
    conn = get_db_connection()
    if not conn: return redirect(url_for("admin_payments"))
    try:
        with conn.cursor() as cursor:
            cursor.execute("DELETE FROM pagamentos_servidor WHERE id = %s", (payment_id,))
            conn.commit()
        flash("Pagamento excluido.", "warning")
    finally:
        conn.close()
    return redirect(url_for("admin_payments"))


@app.route('/admin/backups')
@login_required
def admin_backups():
    conn = get_db_connection()
    if not conn: return "Erro ao conectar ao banco de dados.", 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM backups_servidor ORDER BY criado_em DESC LIMIT 100")
            backups = cursor.fetchall()
        return render_template("backups.html", backups=backups, confirmation_text=RESTORE_CONFIRMATION_TEXT)
    finally:
        conn.close()


@app.route('/admin/backups/create', methods=['POST'])
@login_required
def admin_backup_create():
    try:
        backup = create_full_server_backup(tipo="manual", criado_por="admin")
        flash(f"Backup completo gerado: {backup['name']}", "success")
    except Exception as exc:
        flash(f"Erro ao gerar backup: {exc}", "danger")
    return redirect(url_for("admin_backups"))


@app.route('/admin/backups/<int:backup_id>/download')
@login_required
def admin_backup_download(backup_id):
    conn = get_db_connection()
    if not conn: abort(500)
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM backups_servidor WHERE id = %s", (backup_id,))
            backup = cursor.fetchone()
        if not backup:
            abort(404)
        backup_path = Path(backup["caminho_arquivo"])
        backups_root = ensure_storage_dirs() / "backups"
        if not backup_path.exists() or not is_safe_child_path(backups_root, backup_path):
            abort(404)
        return send_file(backup_path, as_attachment=True, download_name=backup_path.name)
    finally:
        conn.close()


@app.route('/admin/backups/restore', methods=['POST'])
@login_required
def admin_backup_restore():
    confirmation = request.form.get("confirmation", "").strip()
    if confirmation != RESTORE_CONFIRMATION_TEXT:
        flash("Confirmacao de restauracao invalida.", "danger")
        return redirect(url_for("admin_backups"))
    uploaded = request.files.get("backup_zip")
    if not uploaded or not uploaded.filename or not allowed_file(uploaded.filename, {"zip"}):
        flash("Envie um arquivo ZIP de backup valido.", "danger")
        return redirect(url_for("admin_backups"))

    try:
        upload_name = f"restore_upload_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}_{safe_filename(uploaded.filename)}"
        zip_path = save_uploaded_file(uploaded, ensure_storage_dirs() / "uploads", upload_name)
        report = restore_full_server_backup(zip_path)
        flash(
            f"Backup restaurado. Tabelas: {len(report['tabelas_restauradas'])}; arquivos: {report['arquivos_restaurados']}.",
            "success",
        )
    except Exception as exc:
        flash(f"Erro ao restaurar backup: {exc}", "danger")
    return redirect(url_for("admin_backups"))


@app.route('/api/validar', methods=['POST'])
@require_hmac_signature
def api_validar():
    dados = request.get_json(silent=True) or {}
    chave = dados.get('chave')
    hw_id = dados.get('hwid')
    if not chave or not hw_id:
        return jsonify({"status": "ERRO", "mensagem": "Dados incompletos."}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"status": "ERRO", "mensagem": "Falha interna do servidor."}), 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute(
                "SELECT * FROM licencas WHERE chave_licenca = %s AND hardware_id = %s",
                (chave, hw_id),
            )
            licenca = cursor.fetchone()
    finally:
        conn.close()

    if not licenca:
        return jsonify({"status": "INVALIDA", "mensagem": "Licença não encontrada."})
    if str(licenca.get("status") or "").upper() == "INATIVA":
        return jsonify({"status": "EXPIRADO", "mensagem": "Licença desativada."})
    if is_license_expired(licenca):
        return jsonify({"status": "EXPIRADO", "mensagem": "Licença expirada."})

    data_exp = license_expiration_date(licenca)
    if data_exp is None:
        return jsonify({
            "status": "sucesso",
            "data_expiracao": "Vitalícia",
            "timezone": str(BUSINESS_TIMEZONE),
        })

    data_exp_str = datetime.datetime.combine(
        data_exp,
        datetime.time(23, 59, 59),
    ).strftime('%Y-%m-%d %H:%M:%S')
    return jsonify({
        "status": "sucesso",
        "data_expiracao": data_exp_str,
        "dias_restantes": license_days_remaining(licenca),
        "timezone": str(BUSINESS_TIMEZONE),
    })

@app.route('/api/verificar_trial', methods=['POST'])
@require_hmac_signature
def api_verificar_trial():
    dados = request.get_json(silent=True) or {}
    hw_id = dados.get('hwid')
    nome_loja = dados.get('nome')
    email_loja = dados.get('email')
    whatsapp_loja = dados.get('whatsapp')

    if not hw_id:
        return jsonify({"status": "erro", "mensagem": "HWID ausente."}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"status": "erro"}), 500

    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM trials WHERE hwid = %s", (hw_id,))
            trial = cursor.fetchone()
            dias_restantes = 0
            hoje = business_today()
            if not trial:
                user_ip = request.headers.get('Fly-Client-IP', request.remote_addr)
                try:
                    cursor.execute(
                        """
                        INSERT INTO trials (hwid, data_inicio, ip_origem, nome, email, whatsapp)
                        VALUES (%s, %s, %s, %s, %s, %s)
                        """,
                        (hw_id, hoje, user_ip, nome_loja, email_loja, whatsapp_loja),
                    )
                except Exception:
                    conn.rollback()
                    cursor.execute(
                        "INSERT INTO trials (hwid, data_inicio) VALUES (%s, %s)",
                        (hw_id, hoje),
                    )
                conn.commit()
                dias_restantes = TRIAL_DURATION_DAYS
            else:
                dias_passados = (hoje - trial['data_inicio']).days
                dias_restantes = max(0, TRIAL_DURATION_DAYS - dias_passados)
                if nome_loja and not trial.get('nome'):
                    cursor.execute(
                        "UPDATE trials SET nome=%s, email=%s, whatsapp=%s WHERE id=%s",
                        (nome_loja, email_loja, whatsapp_loja, trial['id']),
                    )
                    conn.commit()
            return jsonify({
                "status": "sucesso",
                "dias_restantes": dias_restantes,
                "timezone": str(BUSINESS_TIMEZONE),
            })
    finally:
        conn.close()

@app.route('/api/ativar', methods=['POST'])
@require_hmac_signature
def api_ativar():
    dados = request.get_json(silent=True) or {}
    chave = dados.get('chave')
    hw_id = dados.get('hwid')
    if not chave or not hw_id:
        return jsonify({"status": "ERRO"}), 400
    conn = get_db_connection()
    if not conn:
        return jsonify({"status": "ERRO", "mensagem": "Falha interna do servidor."}), 500
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            cursor.execute("SELECT * FROM licencas WHERE chave_licenca = %s", (chave,))
            licenca = cursor.fetchone()
            if not licenca:
                return jsonify({"status": "INVALIDA", "mensagem": "Chave não encontrada."})
            if str(licenca.get("status") or "").upper() == "INATIVA":
                return jsonify({"status": "EXPIRADO", "mensagem": "Licença desativada."})
            if licenca.get("hardware_id") and licenca["hardware_id"] != hw_id:
                return jsonify({"status": "INVALIDA", "mensagem": "Chave em uso."})
            if is_license_expired(licenca):
                return jsonify({"status": "EXPIRADO", "mensagem": "Chave expirada."})

            cursor.execute(
                """
                UPDATE licencas
                SET hardware_id = %s, status = 'ATIVA'
                WHERE chave_licenca = %s
                """,
                (hw_id, chave),
            )
            conn.commit()
            dias_restantes = license_days_remaining(licenca)
        return jsonify({
            "status": "sucesso",
            "mensagem": "Ativada!",
            "dias_restantes": dias_restantes,
            "timezone": str(BUSINESS_TIMEZONE),
        })
    finally:
        conn.close()

ensure_storage_dirs()

if __name__ == '__main__':
    port = int(os.environ.get("PORT", 8080))
    debug_enabled = os.environ.get("FLASK_DEBUG", "false").lower() in ("1", "true", "yes")
    app.run(host='0.0.0.0', port=port, debug=debug_enabled)
