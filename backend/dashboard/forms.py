from django import forms

from accounts.models import User
from facilities.models import Building, Category
from maintenance.models import ServiceRequest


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
