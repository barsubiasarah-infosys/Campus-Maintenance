from django import forms
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError

from accounts.models import User
from dashboard.queries import is_last_active_admin
from facilities.models import Building, Category, Room
from maintenance.models import ServiceRequest
from reports.queries import get_workload_report


class WebLoginForm(forms.Form):
    email = forms.EmailField(
        label="Email",
        widget=forms.EmailInput(
            attrs={
                "autocomplete": "email",
                "placeholder": "admin@campusfix.test",
                "autofocus": True,
            }
        ),
    )
    password = forms.CharField(
        label="Password",
        strip=False,
        widget=forms.PasswordInput(
            attrs={
                "autocomplete": "current-password",
                "placeholder": "Enter your password",
            }
        ),
    )


class TechnicianChoiceField(forms.ModelChoiceField):
    def label_from_instance(self, obj):
        return obj.get_full_name() or obj.email


class WorkloadTechnicianChoiceField(forms.ModelChoiceField):
    def label_from_instance(self, obj):
        name = obj.get_full_name() or obj.email
        open_jobs = getattr(obj, "open_jobs", 0)
        job_word = "open job" if open_jobs == 1 else "open jobs"
        return f"{name} ({open_jobs} {job_word})"


class RequestFilterForm(forms.Form):
    q = forms.CharField(
        label="Search",
        required=False,
        widget=forms.TextInput(
            attrs={
                "type": "search",
                "placeholder": "Reference, title, or description",
            }
        ),
    )
    priority = forms.ChoiceField(
        label="Priority",
        required=False,
        choices=[("", "All priorities"), *ServiceRequest.Priority.choices],
    )
    category = forms.ModelChoiceField(
        label="Category",
        required=False,
        queryset=Category.objects.order_by("name"),
        empty_label="All categories",
    )
    building = forms.ModelChoiceField(
        label="Building",
        required=False,
        queryset=Building.objects.order_by("name"),
        empty_label="All buildings",
    )
    technician = TechnicianChoiceField(
        label="Technician",
        required=False,
        queryset=User.objects.filter(
            role=User.Role.TECHNICIAN, is_active=True
        ).order_by("first_name", "last_name", "email"),
        empty_label="All technicians",
    )
    created_after = forms.DateField(
        label="Created after",
        required=False,
        widget=forms.DateInput(attrs={"type": "date"}),
    )
    created_before = forms.DateField(
        label="Created before",
        required=False,
        widget=forms.DateInput(attrs={"type": "date"}),
    )
    ordering = forms.ChoiceField(
        label="Sort by",
        required=False,
        choices=[
            ("-created_at", "Newest first"),
            ("created_at", "Oldest first"),
            ("-priority", "Priority (urgent first)"),
            ("priority", "Priority (low first)"),
            ("status", "Status"),
        ],
    )


class NoteForm(forms.Form):
    note = forms.CharField(
        label="Note (optional)",
        required=False,
        widget=forms.Textarea(
            attrs={
                "rows": 2,
                "placeholder": "Optional note for the audit trail",
            }
        ),
    )


class AssignForm(forms.Form):
    technician = WorkloadTechnicianChoiceField(
        label="Technician",
        queryset=User.objects.none(),
        required=True,
        empty_label="Select a technician",
    )
    priority = forms.ChoiceField(
        label="Priority",
        choices=ServiceRequest.Priority.choices,
        required=False,
    )
    note = forms.CharField(
        label="Note (optional)",
        required=False,
        widget=forms.Textarea(
            attrs={
                "rows": 2,
                "placeholder": "Optional dispatch instructions",
            }
        ),
    )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["technician"].queryset = get_workload_report()


class SetPriorityForm(forms.Form):
    priority = forms.ChoiceField(
        label="Priority",
        choices=ServiceRequest.Priority.choices,
        required=True,
    )
    note = forms.CharField(
        label="Note (optional)",
        required=False,
        widget=forms.Textarea(
            attrs={
                "rows": 2,
                "placeholder": "Optional reason for priority change",
            }
        ),
    )


class BuildingForm(forms.ModelForm):
    class Meta:
        model = Building
        fields = ["name", "code"]
        labels = {
            "name": "Building name",
            "code": "Building code",
        }
        help_texts = {
            "code": "Short unique identifier stored in uppercase (for example, SCI or ENG).",
        }
        widgets = {
            "name": forms.TextInput(attrs={"placeholder": "Science Hall"}),
            "code": forms.TextInput(attrs={"placeholder": "SCI"}),
        }

    def clean_name(self):
        name = (self.cleaned_data.get("name") or "").strip()
        if not name:
            raise forms.ValidationError("Building name is required.")
        qs = Building.objects.filter(name__iexact=name)
        if self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise forms.ValidationError("A building with this name already exists.")
        return name

    def clean_code(self):
        code = (self.cleaned_data.get("code") or "").strip().upper()
        if not code:
            raise forms.ValidationError("Building code is required.")
        qs = Building.objects.filter(code__iexact=code)
        if self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise forms.ValidationError("A building with this code already exists.")
        return code


class RoomForm(forms.ModelForm):
    class Meta:
        model = Room
        fields = ["building", "name", "floor"]
        labels = {
            "building": "Building",
            "name": "Room name",
            "floor": "Floor (optional)",
        }
        widgets = {
            "name": forms.TextInput(attrs={"placeholder": "Room 101 - Lecture Hall"}),
            "floor": forms.TextInput(attrs={"placeholder": "1F"}),
        }

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["building"].queryset = Building.objects.order_by("name")
        self.fields["building"].empty_label = "Select a building"

    def clean_name(self):
        name = (self.cleaned_data.get("name") or "").strip()
        if not name:
            raise forms.ValidationError("Room name is required.")
        return name

    def clean_floor(self):
        return (self.cleaned_data.get("floor") or "").strip()

    def clean(self):
        cleaned = super().clean()
        building = cleaned.get("building")
        name = cleaned.get("name")
        if building and name:
            qs = Room.objects.filter(building=building, name__iexact=name)
            if self.instance.pk:
                qs = qs.exclude(pk=self.instance.pk)
            if qs.exists():
                self.add_error(
                    "name",
                    "A room with this name already exists in the selected building.",
                )
        return cleaned


class CategoryForm(forms.ModelForm):
    class Meta:
        model = Category
        fields = ["name"]
        labels = {
            "name": "Category name",
        }
        widgets = {
            "name": forms.TextInput(attrs={"placeholder": "Electrical"}),
        }

    def clean_name(self):
        name = (self.cleaned_data.get("name") or "").strip()
        if not name:
            raise forms.ValidationError("Category name is required.")
        qs = Category.objects.filter(name__iexact=name)
        if self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise forms.ValidationError("A category with this name already exists.")
        return name


class UserFilterForm(forms.Form):
    q = forms.CharField(
        label="Search",
        required=False,
        widget=forms.TextInput(
            attrs={
                "type": "search",
                "placeholder": "Name or email",
            }
        ),
    )
    role = forms.ChoiceField(
        label="Role",
        required=False,
        choices=[("", "All roles"), *User.Role.choices],
    )
    active = forms.ChoiceField(
        label="Status",
        required=False,
        choices=[
            ("", "All statuses"),
            ("active", "Active"),
            ("inactive", "Inactive"),
        ],
    )


class UserCreateForm(forms.Form):
    email = forms.EmailField(
        label="Email",
        widget=forms.EmailInput(
            attrs={
                "autocomplete": "off",
                "placeholder": "user@campusfix.test",
            }
        ),
    )
    first_name = forms.CharField(
        label="First name",
        max_length=150,
        widget=forms.TextInput(attrs={"placeholder": "First name"}),
    )
    last_name = forms.CharField(
        label="Last name",
        max_length=150,
        widget=forms.TextInput(attrs={"placeholder": "Last name"}),
    )
    role = forms.ChoiceField(
        label="Role",
        choices=User.Role.choices,
    )
    phone = forms.CharField(
        label="Phone (optional)",
        max_length=20,
        required=False,
        widget=forms.TextInput(attrs={"placeholder": "09171234567"}),
    )
    department = forms.CharField(
        label="Department (optional)",
        max_length=120,
        required=False,
        widget=forms.TextInput(attrs={"placeholder": "College or unit"}),
    )
    temporary_password = forms.CharField(
        label="Temporary password",
        strip=False,
        help_text="Minimum 8 characters. Users can change it later in the mobile app.",
        widget=forms.PasswordInput(
            attrs={
                "autocomplete": "new-password",
                "placeholder": "Enter a temporary password",
            }
        ),
    )

    def clean_email(self):
        email = User.objects.normalize_email(self.cleaned_data.get("email"))
        if not email:
            raise forms.ValidationError("An email address is required.")
        if User.objects.filter(email__iexact=email).exists():
            raise forms.ValidationError("A user with this email address already exists.")
        return email

    def clean_first_name(self):
        value = (self.cleaned_data.get("first_name") or "").strip()
        if not value:
            raise forms.ValidationError("First name is required.")
        return value

    def clean_last_name(self):
        value = (self.cleaned_data.get("last_name") or "").strip()
        if not value:
            raise forms.ValidationError("Last name is required.")
        return value

    def clean_role(self):
        role = (self.cleaned_data.get("role") or "").strip()
        if role not in User.Role.values:
            raise forms.ValidationError("Select a valid role.")
        return role

    def clean_phone(self):
        return (self.cleaned_data.get("phone") or "").strip()

    def clean_department(self):
        return (self.cleaned_data.get("department") or "").strip()

    def clean(self):
        cleaned = super().clean()
        password = cleaned.get("temporary_password")
        if password:
            candidate = User(
                email=cleaned.get("email") or "",
                first_name=cleaned.get("first_name") or "",
                last_name=cleaned.get("last_name") or "",
                role=cleaned.get("role") or User.Role.REQUESTER,
            )
            try:
                validate_password(password, user=candidate)
            except DjangoValidationError as exc:
                self.add_error("temporary_password", exc)
        return cleaned


class UserEditForm(forms.ModelForm):
    role = forms.ChoiceField(label="Role", choices=User.Role.choices)

    class Meta:
        model = User
        fields = ["email", "first_name", "last_name", "role", "phone", "department"]
        labels = {
            "email": "Email",
            "first_name": "First name",
            "last_name": "Last name",
            "role": "Role",
            "phone": "Phone (optional)",
            "department": "Department (optional)",
        }

    def __init__(self, *args, actor=None, **kwargs):
        self.actor = actor
        super().__init__(*args, **kwargs)
        self.fields["first_name"].required = True
        self.fields["last_name"].required = True

    def clean_email(self):
        email = User.objects.normalize_email(self.cleaned_data.get("email"))
        if not email:
            raise forms.ValidationError("An email address is required.")
        qs = User.objects.filter(email__iexact=email)
        if self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise forms.ValidationError("A user with this email address already exists.")
        return email

    def clean_first_name(self):
        value = (self.cleaned_data.get("first_name") or "").strip()
        if not value:
            raise forms.ValidationError("First name is required.")
        return value

    def clean_last_name(self):
        value = (self.cleaned_data.get("last_name") or "").strip()
        if not value:
            raise forms.ValidationError("Last name is required.")
        return value

    def clean_role(self):
        role = (self.cleaned_data.get("role") or "").strip()
        if role not in User.Role.values:
            raise forms.ValidationError("Select a valid role.")

        if self.instance.pk and role != self.instance.role:
            if is_last_active_admin(self.instance):
                raise forms.ValidationError(
                    "Cannot change the role of the last active administrator."
                )
            if self.actor is not None and self.instance.pk == self.actor.pk:
                raise forms.ValidationError("You cannot change your own role.")
        return role

    def clean_phone(self):
        return (self.cleaned_data.get("phone") or "").strip()

    def clean_department(self):
        return (self.cleaned_data.get("department") or "").strip()


class SetTemporaryPasswordForm(forms.Form):
    new_password = forms.CharField(
        label="New temporary password",
        strip=False,
        help_text="Minimum 8 characters. Active mobile API tokens will be revoked immediately.",
        widget=forms.PasswordInput(
            attrs={
                "autocomplete": "new-password",
                "placeholder": "Enter a new temporary password",
            }
        ),
    )
    confirm_password = forms.CharField(
        label="Confirm temporary password",
        strip=False,
        widget=forms.PasswordInput(
            attrs={
                "autocomplete": "new-password",
                "placeholder": "Re-enter the temporary password",
            }
        ),
    )

    def __init__(self, *args, target_user=None, **kwargs):
        self.target_user = target_user
        super().__init__(*args, **kwargs)

    def clean(self):
        cleaned = super().clean()
        password = cleaned.get("new_password")
        confirm = cleaned.get("confirm_password")
        if password and confirm and password != confirm:
            self.add_error("confirm_password", "Passwords do not match.")
        if password:
            try:
                validate_password(password, user=self.target_user)
            except DjangoValidationError as exc:
                self.add_error("new_password", exc)
        return cleaned
