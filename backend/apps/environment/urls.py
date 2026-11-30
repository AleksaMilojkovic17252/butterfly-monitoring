from django.urls import path

from apps.environment import views

urlpatterns = [
    path("stations", views.StationListView.as_view(), name="station-list"),
]
