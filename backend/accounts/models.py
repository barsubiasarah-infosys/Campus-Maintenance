from django.contrib.auth.base_user import BaseUserManager
from django.contrib.auth.models import AbstractUser
from django.db import models
from django.db.models.functions import Lower


class UserManager(BaseUserManager):
    use_in_migrations = True

    @classmethod
    def normalize_email(cls, email):
        return (email or "").strip().lower()

    def _create_user(self, email, password, **extra_fields):
        normalized_email = self.normalize_email(email)
        if not normalized_email:
            raise ValueError("An email address is required.")
        user = self.model(email=normalized_email, **extra_fields)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_user(self, email, password=None, **extra_fields):
        extra_fields.setdefault("role", User.Role.REQUESTER)
        extra_fields.setdefault("is_staff", False)
        extra_fields.setdefault("is_superuser", False)
        return self._create_user(email, password, **extra_fields)

    def create_superuser(self, email, password=None, **extra_fields):
        extra_fields["role"] = User.Role.ADMIN
        extra_fields["is_staff"] = True
        extra_fields["is_superuser"] = True
        return self._create_user(email, password, **extra_fields)

    def get_by_natural_key(self, username):
        return self.get(**{f"{self.model.USERNAME_FIELD}__iexact": (username or "").strip()})


class User(AbstractUser):
    class Role(models.TextChoices):
        REQUESTER = "requester", "Requester"
        TECHNICIAN = "technician", "Technician"
        ADMIN = "admin", "Administrator"

    username = None
    email = models.EmailField("email address", unique=True)
    first_name = models.CharField("first name", max_length=150)
    last_name = models.CharField("last name", max_length=150)
    role = models.CharField(
        max_length=20,
        choices=Role.choices,
        default=Role.REQUESTER,
        db_index=True,
    )
    phone = models.CharField(max_length=20, blank=True, default="")
    department = models.CharField(max_length=120, blank=True, default="")

    USERNAME_FIELD = "email"
    REQUIRED_FIELDS = ["first_name", "last_name"]

    objects = UserManager()

    class Meta:
        ordering = ["email"]
        constraints = [
            models.UniqueConstraint(
                Lower("email"),
                name="uniq_user_email_ci",
            ),
        ]

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._initial_password = self.password
        self._rehash_in_progress = False

    def check_password(self, raw_password):
        self._rehash_in_progress = True
        try:
            return super().check_password(raw_password)
        finally:
            self._rehash_in_progress = False

    def clean(self):
        super().clean()
        self.email = self.__class__.objects.normalize_email(self.email)

    def save(self, *args, **kwargs):
        is_existing = self.pk is not None and not self._state.adding
        update_fields = kwargs.get("update_fields")
        password_in_scope = update_fields is None or "password" in update_fields
        active_in_scope = update_fields is None or "is_active" in update_fields

        password_changed = (
            is_existing
            and password_in_scope
            and not getattr(self, "_rehash_in_progress", False)
            and self.password != getattr(self, "_initial_password", self.password)
        )
        deactivated = is_existing and active_in_scope and not self.is_active

        self.email = self.__class__.objects.normalize_email(self.email)
        if self.role == self.Role.ADMIN:
            self.is_staff = True
            self.is_superuser = True
            if update_fields is not None:
                kwargs["update_fields"] = set(update_fields) | {"is_staff", "is_superuser"}
        else:
            self.is_staff = False
            self.is_superuser = False
            if update_fields is not None:
                kwargs["update_fields"] = set(update_fields) | {"is_staff", "is_superuser"}

        super().save(*args, **kwargs)
        self._initial_password = self.password

        if password_changed or deactivated:
            from rest_framework.authtoken.models import Token

            Token.objects.filter(user_id=self.pk).delete()

    def __str__(self):
        return self.email
