from django.urls import path

from apps.mfapi import views

urlpatterns = [
    path("mf/", views.LandingView.as_view(), name="mf-landing"),
    path("mf/conformance", views.ConformanceView.as_view(), name="mf-conformance"),
    path("mf/collections", views.CollectionListView.as_view(), name="mf-collections"),
    path(
        "mf/collections/<str:collection_id>",
        views.CollectionView.as_view(),
        name="mf-collection",
    ),
    path(
        "mf/collections/<str:collection_id>/items",
        views.ItemListView.as_view(),
        name="mf-items",
    ),
    path(
        "mf/collections/<str:collection_id>/items/<str:feature_id>",
        views.ItemView.as_view(),
        name="mf-item",
    ),
]
