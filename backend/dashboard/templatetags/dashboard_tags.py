from django import template

register = template.Library()


@register.simple_tag(takes_context=True)
def query_params(context, **updates):
    """Return URL-encoded current GET parameters with keys updated or removed."""
    request = context.get("request")
    if request is None:
        return ""
    params = request.GET.copy()
    for key, value in updates.items():
        if value is None or value == "":
            params.pop(key, None)
        else:
            params[key] = str(value)
    return params.urlencode()
