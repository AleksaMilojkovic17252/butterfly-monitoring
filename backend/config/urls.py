from django.contrib import admin
from django.urls import include, path

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/v1/auth/", include("apps.accounts.urls")),
    path("api/v1/", include("apps.projects.urls")),
    path("api/v1/", include("apps.transects.urls")),
    path("api/v1/", include("apps.surveys.urls")),
    path("api/v1/", include("apps.observations.urls")),
    path("api/v1/", include("apps.resources.urls")),
    path("api/v1/", include("apps.exports.urls")),
    path("api/v1/", include("apps.environment.urls")),
    path("api/v1/", include("apps.sync.urls")),
    path("api/v1/", include("apps.core.urls")),
    path("api/v1/", include("apps.mfapi.urls")),
]
