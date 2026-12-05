from django import forms
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db.models import Q

from accounts.models import User
from dashboard.queries import is_last_active_admin
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, ServiceRequest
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
            ("sla_due_at", "SLA due (soonest)"),
            ("-sla_due_at", "SLA due (latest)"),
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


class RequesterChoiceField(forms.ModelChoiceField):
    def label_from_instance(self, obj):
        full = obj.get_full_name().strip()
        return f"{full} ({obj.email})" if full else obj.email


class RoomChoiceField(forms.ModelChoiceField):
    def label_from_instance(self, obj):
        floor_part = f" · {obj.floor}" if obj.floor else ""
        return f"{obj.name}{floor_part}"


class AdminRequestCreateForm(forms.Form):
    requester = RequesterChoiceField(
        label="Requester",
        queryset=User.objects.none(),
        empty_label="Select a requester",
    )
    category = forms.ModelChoiceField(
        label="Category",
        queryset=Category.objects.none(),
        empty_label="Select a category",
    )
    building = forms.ModelChoiceField(
        label="Building",
        queryset=Building.objects.none(),
        empty_label="Select a building",
    )
    room = RoomChoiceField(
        label="Room (optional)",
        queryset=Room.objects.none(),
        required=False,
        empty_label="General building area (no specific room)",
    )
    priority = forms.ChoiceField(
        label="Priority",
        choices=ServiceRequest.Priority.choices,
        initial=ServiceRequest.Priority.MEDIUM,
    )
    title = forms.CharField(
        label="Title",
        max_length=120,
        widget=forms.TextInput(
            attrs={"placeholder": "Brief summary of the maintenance issue"}
        ),
    )
    description = forms.CharField(
        label="Description",
        widget=forms.Textarea(
            attrs={
                "rows": 4,
                "placeholder": "Describe the issue, exact location details, and urgency",
            }
        ),
    )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["requester"].queryset = User.objects.filter(
            role=User.Role.REQUESTER, is_active=True
        ).order_by("first_name", "last_name", "email")
        self.fields["category"].queryset = Category.objects.filter(
            is_active=True
        ).order_by("name")
        self.fields["building"].queryset = Building.objects.filter(
            is_active=True
        ).order_by("name")
        self.fields["room"].queryset = (
            Room.objects.filter(is_active=True, building__is_active=True)
            .select_related("building")
            .order_by("building__name", "floor", "name")
        )

    def clean_title(self):
        val = (self.cleaned_data.get("title") or "").strip()
        if not val:
            raise forms.ValidationError("Title is required.")
        return val

    def clean_description(self):
        val = (self.cleaned_data.get("description") or "").strip()
        if not val:
            raise forms.ValidationError("Description is required.")
        return val

    def clean(self):
        cleaned = super().clean()
        building = cleaned.get("building")
        room = cleaned.get("room")
        if room is not None and building is not None and room.building_id != building.id:
            self.add_error(
                "room", "Selected room does not belong to the selected building."
            )
        return cleaned


class AdminRequestEditForm(forms.Form):
    category = forms.ModelChoiceField(
        label="Category",
        queryset=Category.objects.none(),
        empty_label="Select a category",
    )
    building = forms.ModelChoiceField(
        label="Building",
        queryset=Building.objects.none(),
        empty_label="Select a building",
    )
    room = RoomChoiceField(
        label="Room (optional)",
        queryset=Room.objects.none(),
        required=False,
        empty_label="General building area (no specific room)",
    )
    title = forms.CharField(
        label="Title",
        max_length=120,
        widget=forms.TextInput(
            attrs={"placeholder": "Brief summary of the maintenance issue"}
        ),
    )
    description = forms.CharField(
        label="Description",
        widget=forms.Textarea(
            attrs={
                "rows": 4,
                "placeholder": "Describe the issue and exact location details",
            }
        ),
    )

    def __init__(self, *args, request_obj=None, **kwargs):
        self.request_obj = request_obj
        if request_obj is not None and "initial" not in kwargs:
            kwargs["initial"] = {
                "category": request_obj.category_id,
                "building": request_obj.building_id,
                "room": request_obj.room_id,
                "title": request_obj.title,
                "description": request_obj.description,
            }
        super().__init__(*args, **kwargs)
        cat_q = Q(is_active=True)
        bldg_q = Q(is_active=True)
        room_q = Q(is_active=True, building__is_active=True)
        if request_obj is not None:
            cat_q |= Q(pk=request_obj.category_id)
            bldg_q |= Q(pk=request_obj.building_id)
            if request_obj.room_id:
                room_q |= Q(pk=request_obj.room_id)
        self.fields["category"].queryset = Category.objects.filter(cat_q).order_by(
            "name"
        )
        self.fields["building"].queryset = Building.objects.filter(bldg_q).order_by(
            "name"
        )
        self.fields["room"].queryset = (
            Room.objects.filter(room_q)
            .select_related("building")
            .order_by("building__name", "floor", "name")
        )

    def clean_title(self):
        val = (self.cleaned_data.get("title") or "").strip()
        if not val:
            raise forms.ValidationError("Title is required.")
        return val

    def clean_description(self):
        val = (self.cleaned_data.get("description") or "").strip()
        if not val:
            raise forms.ValidationError("Description is required.")
        return val

    def clean(self):
        cleaned = super().clean()
        building = cleaned.get("building")
        room = cleaned.get("room")
        if room is not None and building is not None and room.building_id != building.id:
            self.add_error(
                "room", "Selected room does not belong to the selected building."
            )
        return cleaned


class ReasonForm(forms.Form):
    reason = forms.CharField(
        label="Reason",
        required=True,
        widget=forms.Textarea(
            attrs={
                "rows": 2,
                "placeholder": "Provide a clear reason for the requester and audit log",
            }
        ),
    )

    def clean_reason(self):
        val = (self.cleaned_data.get("reason") or "").strip()
        if not val:
            raise forms.ValidationError("Reason is required.")
        return val


class ReassignForm(forms.Form):
    technician = WorkloadTechnicianChoiceField(
        label="New technician",
        queryset=User.objects.none(),
        required=True,
        empty_label="Select a technician",
    )
    reason = forms.CharField(
        label="Reason",
        required=True,
        widget=forms.Textarea(
            attrs={
                "rows": 2,
                "placeholder": "Reason for reassigning this request",
            }
        ),
    )

    def __init__(self, *args, current_technician_id=None, workload_qs=None, **kwargs):
        super().__init__(*args, **kwargs)
        qs = workload_qs if workload_qs is not None else get_workload_report()
        if current_technician_id is not None:
            qs = qs.exclude(pk=current_technician_id)
        self.fields["technician"].queryset = qs

    def clean_reason(self):
        val = (self.cleaned_data.get("reason") or "").strip()
        if not val:
            raise forms.ValidationError("Reassignment reason is required.")
        return val


class AdminAttachmentUploadForm(forms.Form):
    kind = forms.ChoiceField(
        label="Photo type",
        choices=RequestAttachment.Kind.choices,
        initial=RequestAttachment.Kind.EVIDENCE,
    )
    file = forms.FileField(
        label="Image file",
        help_text="JPEG, PNG, or WebP, max 5 MB (up to 5 per type).",
        widget=forms.ClearableFileInput(
            attrs={"accept": ".jpg,.jpeg,.png,.webp,image/jpeg,image/png,image/webp"}
        ),
    )


class AdminWorkLogEditForm(forms.Form):
    notes = forms.CharField(
        label="Work log notes",
        required=True,
        widget=forms.Textarea(attrs={"rows": 3}),
    )

    def clean_notes(self):
        val = (self.cleaned_data.get("notes") or "").strip()
        if not val:
            raise forms.ValidationError("Work log notes are required.")
        return val


class CommentForm(forms.Form):
    body = forms.CharField(
        label="Comment",
        required=True,
        max_length=2000,
        widget=forms.Textarea(
            attrs={
                "rows": 3,
                "placeholder": "Write a message to the requester and assigned technician...",
            }
        ),
    )

    def clean_body(self):
        val = (self.cleaned_data.get("body") or "").strip()
        if not val:
            raise forms.ValidationError("Comment body is required.")
        return val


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
        confirm = cleaned.get("confirm_password")
        if password and confirm and password != confirm:
            self.add_error("confirm_password", "Passwords do not match.")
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
