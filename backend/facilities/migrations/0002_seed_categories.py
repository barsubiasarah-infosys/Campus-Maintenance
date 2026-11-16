from django.db import migrations

SEED_CATEGORIES = [
    "Electrical",
    "Plumbing",
    "Furniture",
    "Classroom",
    "Building/Structure",
    "IT Equipment",
    "Other",
]


def seed_categories(apps, schema_editor):
    Category = apps.get_model("facilities", "Category")
    for name in SEED_CATEGORIES:
        Category.objects.get_or_create(name=name, defaults={"is_active": True})


def unseed_categories(apps, schema_editor):
    Category = apps.get_model("facilities", "Category")
    Category.objects.filter(name__in=SEED_CATEGORIES, service_requests__isnull=True).delete()


class Migration(migrations.Migration):
    dependencies = [
        ("facilities", "0001_initial"),
    ]

    operations = [
        migrations.RunPython(seed_categories, unseed_categories),
    ]
