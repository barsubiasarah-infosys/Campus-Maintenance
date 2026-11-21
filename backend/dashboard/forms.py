from django import forms

from accounts.models import User
from facilities.models import Building, Category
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
