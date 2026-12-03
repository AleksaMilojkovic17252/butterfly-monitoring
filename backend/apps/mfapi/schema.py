"""drf-spectacular cannot describe the /ogc Basic class by itself (a subclass of DRF's)."""

from drf_spectacular.extensions import OpenApiAuthenticationExtension


class OgcBasicScheme(OpenApiAuthenticationExtension):
    target_class = "apps.accounts.authentication.OgcBasicAuthentication"
    name = "ogcBasicAuth"

    def get_security_definition(self, auto_schema):
        return {"type": "http", "scheme": "basic"}
