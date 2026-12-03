import os
from datetime import timedelta
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent


def env_bool(name, default=False):
    return os.environ.get(name, str(default)).strip().lower() in ("1", "true", "yes", "on")


def env_list(name, default=""):
    return [v.strip() for v in os.environ.get(name, default).split(",") if v.strip()]


SECRET_KEY = os.environ["DJANGO_SECRET_KEY"]
DEBUG = env_bool("DJANGO_DEBUG")
ALLOWED_HOSTS = env_list("ALLOWED_HOSTS", "localhost,127.0.0.1")
CSRF_TRUSTED_ORIGINS = env_list("CSRF_TRUSTED_ORIGINS")
# nginx (and Tailscale serve in front of it) terminate HTTPS, so trust the forwarded scheme.
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
# Django's default ("same-origin") sends no Referer to other sites, and tile.openstreetmap.org
# answers 403 "Access blocked" to tile requests without one (admin map widget, T016).
SECURE_REFERRER_POLICY = "strict-origin-when-cross-origin"
USE_X_FORWARDED_HOST = True

INSTALLED_APPS = [
    # apps.core first so its admin/base_site.html beats the stock one (T014).
    "apps.core",
    "apps.core.admin_config.CoreAdminConfig",  # django.contrib.admin with our AdminSite
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "django.contrib.gis",
    "rest_framework",
    "drf_spectacular",
    "storages",
    "simple_history",
    "import_export",
    "rest_framework_simplejwt.token_blacklist",
    "rest_framework.authtoken",
    "apps.accounts",
    "apps.projects",
    "apps.catalogues",
    "apps.transects",
    "apps.surveys",
    "apps.observations",
    "apps.resources",
    "apps.sync",
    "apps.validation",
    "apps.exports",
    "apps.environment",
    "apps.reports",
    "apps.mobility",
    "apps.mfapi",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
    "simple_history.middleware.HistoryRequestMiddleware",
]

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

DATABASES = {
    "default": {
        "ENGINE": "django.contrib.gis.db.backends.postgis",
        "NAME": os.environ.get("POSTGRES_DB", "butterfly"),
        "USER": os.environ.get("DJANGO_DB_USER", "django_app"),
        "PASSWORD": os.environ["DJANGO_DB_PASSWORD"],
        "HOST": os.environ.get("DB_HOST", "db"),
        "PORT": os.environ.get("DB_PORT", "5432"),
    }
}

AUTH_USER_MODEL = "accounts.User"
AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator"},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

LANGUAGE_CODE = "en-us"
# UTC everywhere on the server; the app converts to local time for display (D-039).
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

STATIC_URL = "/static/"
STATIC_ROOT = BASE_DIR / "staticfiles"

# Seed files and the cached GBIF responses (T024). Mounted from database/seeds in dev.
SEEDS_DIR = Path(os.environ.get("SEEDS_DIR", "/seeds"))
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# FROST-Server (SensorThings) as containers reach it; station registration (T078) writes to it.
FROST_URL = os.environ.get("FROST_URL", "http://frost:8080/FROST-Server/v1.1")
# FROST's admin user (T115, infrastructure/frost/users.sh). Writes need it; reads work without it.
FROST_ADMIN_USER = os.environ.get("FROST_ADMIN_USER", "")
FROST_ADMIN_PASSWORD = os.environ.get("FROST_ADMIN_PASSWORD", "")
# Also store the station values at the time of each observation (T081), not only for the visit.
STA_AT_OBSERVATION_SNAPSHOTS = (
    os.environ.get("STA_AT_OBSERVATION_SNAPSHOTS", "false").lower() == "true"
)
# pygeoapi as containers reach it, past nginx and its login; EDR snapshots (T084) read from it.
PYGEOAPI_INTERNAL_URL = os.environ.get("PYGEOAPI_INTERNAL_URL", "http://pygeoapi:5000/ogc")
# The walk forecast (T117, D-130): where `fetch_weather_forecast` downloads from, and the file it
# writes for pygeoapi's `weather-forecast` collection (a .json file beside it says what it holds).
ECMWF_OPEN_DATA_URL = os.environ.get("ECMWF_OPEN_DATA_URL", "https://data.ecmwf.int/forecasts")
# Not from the environment: compose mounts data/edr there, and pygeoapi reads this very file.
WEATHER_FORECAST_PATH = "/data/edr/weather_forecast.nc"

# Photos live in MinIO and are reached only through Django (D-013).
AWS_S3_ENDPOINT_URL = os.environ.get("AWS_S3_ENDPOINT_URL", "http://minio:9000")
AWS_STORAGE_BUCKET_NAME = os.environ.get("AWS_STORAGE_BUCKET_NAME", "photos")
AWS_ACCESS_KEY_ID = os.environ.get("AWS_ACCESS_KEY_ID", "")
AWS_SECRET_ACCESS_KEY = os.environ.get("AWS_SECRET_ACCESS_KEY", "")
AWS_S3_ADDRESSING_STYLE = "path"
AWS_S3_REGION_NAME = "us-east-1"
AWS_DEFAULT_ACL = None
AWS_QUERYSTRING_AUTH = False
AWS_S3_FILE_OVERWRITE = False

STORAGES = {
    "default": {"BACKEND": "storages.backends.s3.S3Storage"},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
}

REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "rest_framework_simplejwt.authentication.JWTAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "EXCEPTION_HANDLER": "apps.core.exceptions.api_exception_handler",
}

SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": timedelta(minutes=15),
    "REFRESH_TOKEN_LIFETIME": timedelta(days=30),
    "ROTATE_REFRESH_TOKENS": True,
    "BLACKLIST_AFTER_ROTATION": True,
    "USER_ID_FIELD": "id",
}

# What a CSV export writes for a missing value; `?na=` overrides it per request (T064).
EXPORT_MISSING_VALUE = "NA"

# Failed-login counter (apps.accounts.services). Per process: exact with one worker (D-032).
CACHES = {"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
LOGIN_MAX_FAILURES = 5
LOGIN_FAILURE_WINDOW = 15 * 60

# Audit log (T018, D-009). Revert is off: it would bypass sync versioning (see core.HistoryAdmin).
SIMPLE_HISTORY_HISTORY_CHANGE_REASON_USE_TEXT_FIELD = True
SIMPLE_HISTORY_REVERT_DISABLED = True

# django-import-export (T023): export needs view; import needs add and change (catalogues/admin.py).
IMPORT_EXPORT_USE_TRANSACTIONS = True
IMPORT_EXPORT_EXPORT_PERMISSION_CODE = "view"

SPECTACULAR_SETTINGS = {
    "TITLE": "Butterfly monitoring API",
    "DESCRIPTION": "Offline-first sync API for butterfly transect surveys.",
    "VERSION": "1.0.0",
    "SERVE_INCLUDE_SCHEMA": False,
    # Several models have a `status` field; name the visit's enum so the names stay stable. The
    # visit's two weather-source fields share one set of choices.
    "ENUM_NAME_OVERRIDES": {
        "VisitStatusEnum": "apps.surveys.models.VisitStatus",
        "WeatherSourceEnum": "apps.surveys.models.WeatherSource",
    },
}
