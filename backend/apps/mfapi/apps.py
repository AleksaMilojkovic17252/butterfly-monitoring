from django.apps import AppConfig


class MfapiConfig(AppConfig):
    name = "apps.mfapi"
    label = "mfapi"

    def ready(self):
        from apps.mfapi import schema  # noqa: F401  (registers the OpenAPI auth extension)
