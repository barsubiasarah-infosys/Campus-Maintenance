from django.db import models
from django.db.models.functions import Lower


class Building(models.Model):
    name = models.CharField(max_length=120, unique=True)
    code = models.CharField(max_length=20, unique=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]
        constraints = [
            models.UniqueConstraint(
                Lower("name"),
                name="uniq_building_name_ci",
            ),
        ]

    def clean(self):
        super().clean()
        if self.name:
            self.name = self.name.strip()
        if self.code:
            self.code = self.code.strip().upper()

    def save(self, *args, **kwargs):
        if self.name:
            self.name = self.name.strip()
        if self.code:
            self.code = self.code.strip().upper()
        super().save(*args, **kwargs)

    def __str__(self):
        return f"{self.name} ({self.code})"


class Room(models.Model):
    building = models.ForeignKey(
        Building,
        on_delete=models.PROTECT,
        related_name="rooms",
    )
    name = models.CharField(max_length=80)
    floor = models.CharField(max_length=20, blank=True, default="")
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["building__name", "floor", "name"]
        constraints = [
            models.UniqueConstraint(
                fields=["building", "name"],
                name="uniq_room_building_name",
            ),
            models.UniqueConstraint(
                "building",
                Lower("name"),
                name="uniq_room_building_name_ci",
            ),
        ]

    def clean(self):
        super().clean()
        if self.name:
            self.name = self.name.strip()
        if self.floor:
            self.floor = self.floor.strip()

    def save(self, *args, **kwargs):
        if self.name:
            self.name = self.name.strip()
        if self.floor:
            self.floor = self.floor.strip()
        super().save(*args, **kwargs)

    def __str__(self):
        return f"{self.building.code} - {self.name}"


class Category(models.Model):
    name = models.CharField(max_length=80, unique=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        verbose_name_plural = "categories"
        ordering = ["name"]
        constraints = [
            models.UniqueConstraint(
                Lower("name"),
                name="uniq_category_name_ci",
            ),
        ]

    def clean(self):
        super().clean()
        if self.name:
            self.name = self.name.strip()

    def save(self, *args, **kwargs):
        if self.name:
            self.name = self.name.strip()
        super().save(*args, **kwargs)

    def __str__(self):
        return self.name
