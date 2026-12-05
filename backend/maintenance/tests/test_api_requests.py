from io import BytesIO

from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.core.management import call_command
from django.test import SimpleTestCase, override_settings
from drf_spectacular.generators import SchemaGenerator
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import ServiceRequest
from maintenance.services import create_request, transition_request


def make_image_upload(filename="photo.jpg", fmt="JPEG", size=(80, 80)):
    img = Image.new("RGB", size, color=(30, 100, 160))
    buf = BytesIO()
    img.save(buf, format=fmt)
    content_type = f"image/{fmt.lower()}"
    return SimpleUploadedFile(filename, buf.getvalue(), content_type=content_type)


class ServiceRequestAPITests(APITestCase):
    def setUp(self):
        cache.clear()
        self.password = "ValidPassword123!"
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password=self.password,
            first_name="Admin",
            last_name="User",
            role=User.Role.ADMIN,
        )
        self.tech1 = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Tech",
            last_name="One",
            role=User.Role.TECHNICIAN,
        )
        self.tech2 = User.objects.create_user(
            email="tech2@campusfix.test",
            password=self.password,
            first_name="Tech",
            last_name="Two",
            role=User.Role.TECHNICIAN,
        )
        self.req1 = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Req",
            last_name="One",
            role=User.Role.REQUESTER,
        )
        self.req2 = User.objects.create_user(
            email="req2@campusfix.test",
            password=self.password,
            first_name="Req",
            last_name="Two",
            role=User.Role.REQUESTER,
        )
        self.building = Building.objects.create(
            name="Engineering Building", code="ENG", is_active=True
        )
        self.room = Room.objects.create(
            building=self.building, name="Room 201", floor="2F", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )

    def tearDown(self):
        cache.clear()

    def test_only_requester_may_create_service_request(self):
        payload = {
            "category": self.category.id,
            "building": self.building.id,
            "room": self.room.id,
            "title": "Sparks from wall outlet",
            "description": "Front row outlet sparks when used.",
            "priority": "high",
        }

        for forbidden_user in (self.admin, self.tech1):
            self.client.force_authenticate(user=forbidden_user)
            res = self.client.post("/api/v1/requests/", payload, format="json")
            self.assertEqual(res.status_code, 403)
            self.assertEqual(res.data["error"]["code"], "permission_denied")

        self.client.force_authenticate(user=self.req1)
        res = self.client.post("/api/v1/requests/", payload, format="json")
        self.assertEqual(res.status_code, 201)
        self.assertEqual(res.data["status"], "submitted")
        self.assertEqual(
            res.data["available_actions"], ["edit", "add_photo", "cancel"]
        )

    def test_scoping_returns_404_for_others_objects_and_403_for_admin_endpoints(self):
        r1 = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Req1 item",
            description="Details",
        )

        # req2 cannot see req1's request -> 404 not_found
        self.client.force_authenticate(user=self.req2)
        res_404 = self.client.get(f"/api/v1/requests/{r1.id}/")
        self.assertEqual(res_404.status_code, 404)
        self.assertEqual(res_404.data["error"]["code"], "not_found")

        # Unassigned tech1 cannot see r1 -> 404 not_found
        self.client.force_authenticate(user=self.tech1)
        self.assertEqual(
            self.client.get(f"/api/v1/requests/{r1.id}/").status_code, 404
        )

        # Admin-only endpoints return 403 permission_denied to requester/technician
        self.client.force_authenticate(user=self.req1)
        for url in [
            f"/api/v1/requests/{r1.id}/review/",
            f"/api/v1/requests/{r1.id}/assign/",
            f"/api/v1/requests/{r1.id}/close/",
            f"/api/v1/requests/{r1.id}/set-priority/",
            "/api/v1/technicians/",
        ]:
            resp = (
                self.client.get(url)
                if url.endswith("technicians/")
                else self.client.post(url, {}, format="json")
            )
            self.assertEqual(resp.status_code, 403)
            self.assertEqual(resp.data["error"]["code"], "permission_denied")

    def test_full_api_lifecycle_and_patch_only_while_submitted(self):
        # 1. Requester creates request
        self.client.force_authenticate(user=self.req1)
        create_res = self.client.post(
            "/api/v1/requests/",
            {
                "category": self.category.id,
                "building": self.building.id,
                "room": self.room.id,
                "title": "Initial title",
                "description": "Initial description",
                "priority": "low",
            },
            format="json",
        )
        self.assertEqual(create_res.status_code, 201)
        req_id = create_res.data["id"]

        # 2. Requester edits while submitted
        patch_res = self.client.patch(
            f"/api/v1/requests/{req_id}/",
            {"title": "Updated title"},
            format="json",
        )
        self.assertEqual(patch_res.status_code, 200)
        self.assertEqual(patch_res.data["title"], "Updated title")

        # 3. Requester uploads evidence photo while submitted
        ev_res = self.client.post(
            f"/api/v1/requests/{req_id}/attachments/",
            {"file": make_image_upload("ev.png", "PNG"), "kind": "evidence"},
            format="multipart",
        )
        self.assertEqual(ev_res.status_code, 201)
        self.assertTrue(ev_res.data["file_url"].startswith("http://testserver/media/"))

        # 4. Admin reviews and assigns
        self.client.force_authenticate(user=self.admin)
        rev_res = self.client.post(
            f"/api/v1/requests/{req_id}/review/",
            {"note": "Checked with department."},
            format="json",
        )
        self.assertEqual(rev_res.status_code, 200)
        self.assertEqual(rev_res.data["status"], "under_review")

        # Requester can no longer PATCH once under_review
        self.client.force_authenticate(user=self.req1)
        late_patch = self.client.patch(
            f"/api/v1/requests/{req_id}/",
            {"title": "Too late"},
            format="json",
        )
        self.assertEqual(late_patch.status_code, 400)
        self.assertEqual(late_patch.data["error"]["code"], "invalid_transition")

        self.client.force_authenticate(user=self.admin)
        assign_res = self.client.post(
            f"/api/v1/requests/{req_id}/assign/",
            {
                "technician": self.tech1.id,
                "priority": "high",
                "note": "Assigned to Tech One.",
            },
            format="json",
        )
        self.assertEqual(assign_res.status_code, 200)
        self.assertEqual(assign_res.data["status"], "assigned")

        # 5. Technician cannot upload photo or worklog while status is 'assigned'
        self.client.force_authenticate(user=self.tech1)
        early_photo = self.client.post(
            f"/api/v1/requests/{req_id}/attachments/",
            {"file": make_image_upload("before.jpg", "JPEG"), "kind": "before"},
            format="multipart",
        )
        self.assertEqual(early_photo.status_code, 400)
        self.assertEqual(early_photo.data["error"]["code"], "invalid_transition")

        early_log = self.client.post(
            f"/api/v1/requests/{req_id}/worklogs/",
            {"notes": "Too early"},
            format="json",
        )
        self.assertEqual(early_log.status_code, 400)
        self.assertEqual(early_log.data["error"]["code"], "invalid_transition")

        # 6. Technician starts work, uploads before & after photos, adds worklog, and completes
        start_res = self.client.post(
            f"/api/v1/requests/{req_id}/start/",
            {"note": "Starting now"},
            format="json",
        )
        self.assertEqual(start_res.status_code, 200)
        self.assertEqual(start_res.data["status"], "in_progress")

        log_res = self.client.post(
            f"/api/v1/requests/{req_id}/worklogs/",
            {"notes": "Replaced broken switch"},
            format="json",
        )
        self.assertEqual(log_res.status_code, 201)

        after_res = self.client.post(
            f"/api/v1/requests/{req_id}/attachments/",
            {"file": make_image_upload("after.webp", "WEBP"), "kind": "after"},
            format="multipart",
        )
        self.assertEqual(after_res.status_code, 201)

        comp_res = self.client.post(
            f"/api/v1/requests/{req_id}/complete/",
            {"completion_notes": "Switch replaced and tested."},
            format="json",
        )
        self.assertEqual(comp_res.status_code, 200)
        self.assertEqual(comp_res.data["status"], "completed")

        # 7. Requester acknowledges resolution
        self.client.force_authenticate(user=self.req1)
        ack_res = self.client.post(
            f"/api/v1/requests/{req_id}/acknowledge/",
            {"note": "Verified working."},
            format="json",
        )
        self.assertEqual(ack_res.status_code, 200)
        self.assertEqual(ack_res.data["status"], "closed")
        self.assertIsNotNone(ack_res.data["acknowledged_at"])

    def test_attachment_validation_rejects_bad_content_oversize_and_over_limit(self):
        req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Attachment test",
            description="Testing attachment rules",
        )
        self.client.force_authenticate(user=self.req1)
        url = f"/api/v1/requests/{req.id}/attachments/"

        # Corrupted non-image bytes with .jpg extension -> 400 file_invalid
        bad_file = SimpleUploadedFile(
            "fake.jpg", b"not-an-image-at-all", content_type="image/jpeg"
        )
        r_bad = self.client.post(
            url, {"file": bad_file, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_bad.status_code, 400)
        self.assertEqual(r_bad.data["error"]["code"], "file_invalid")

        # Oversized (> 5 MB) rejected before decoding -> 400 file_invalid
        big_file = SimpleUploadedFile(
            "huge.jpg",
            b"x" * (5 * 1024 * 1024 + 10),
            content_type="image/jpeg",
        )
        r_big = self.client.post(
            url, {"file": big_file, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_big.status_code, 400)
        self.assertEqual(r_big.data["error"]["code"], "file_invalid")

        # Up to 5 allowed, 6th rejected with file_invalid
        for i in range(5):
            r_ok = self.client.post(
                url,
                {
                    "file": make_image_upload(f"ok_{i}.jpg", "JPEG"),
                    "kind": "evidence",
                },
                format="multipart",
            )
            self.assertEqual(r_ok.status_code, 201)

        r_sixth = self.client.post(
            url,
            {"file": make_image_upload("sixth.jpg", "JPEG"), "kind": "evidence"},
            format="multipart",
        )
        self.assertEqual(r_sixth.status_code, 400)
        self.assertEqual(r_sixth.data["error"]["code"], "file_invalid")

    def test_priority_severity_ordering_and_filters(self):
        priorities = ["low", "urgent", "medium", "high"]
        for p in priorities:
            create_request(
                requester=self.req1,
                category=self.category,
                building=self.building,
                room=self.room,
                title=f"Item {p}",
                description="Priority ordering check",
                priority=p,
            )

        self.client.force_authenticate(user=self.admin)
        asc = self.client.get("/api/v1/requests/?ordering=priority")
        self.assertEqual(asc.status_code, 200)
        self.assertEqual(
            [item["priority"] for item in asc.data["results"]],
            ["low", "medium", "high", "urgent"],
        )

        desc = self.client.get("/api/v1/requests/?ordering=-priority")
        self.assertEqual(desc.status_code, 200)
        self.assertEqual(
            [item["priority"] for item in desc.data["results"]],
            ["urgent", "high", "medium", "low"],
        )

    @override_settings(DEMO_PASSWORD="ValidPassword123!", DEBUG=True)
    def test_list_endpoint_with_25_seeded_requests_has_no_n_plus_one_queries(self):
        call_command("seed_demo", "--reset")
        self.assertEqual(ServiceRequest.objects.count(), 25)

        admin_user = User.objects.get(email="admin@campusfix.test")
        self.client.force_authenticate(user=admin_user)

        # Exactly 2 queries when authenticated via force_authenticate (or 3 with Token header):
        # 1) COUNT(*) for pagination
        # 2) SELECT ServiceRequest with select_related(requester, technician, assigned_by, category, building, room)
        with self.assertNumQueries(2):
            res = self.client.get("/api/v1/requests/")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.data["count"], 25)
        self.assertEqual(len(res.data["results"]), 20)

    def test_technicians_workload_endpoint_and_openapi_docs(self):
        req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Workload check",
            description="Details",
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )

        self.client.force_authenticate(user=self.admin)
        tech_res = self.client.get("/api/v1/technicians/")
        self.assertEqual(tech_res.status_code, 200)
        by_email = {t["email"]: t for t in tech_res.data}
        self.assertEqual(by_email["tech1@campusfix.test"]["open_jobs"], 1)
        self.assertEqual(by_email["tech2@campusfix.test"]["open_jobs"], 0)

        schema_res = self.client.get("/api/schema/")
        self.assertEqual(schema_res.status_code, 200)
        docs_res = self.client.get("/api/docs/")
        self.assertEqual(docs_res.status_code, 200)

    def _assert_error_envelope(self, response, expected_status, expected_code):
        self.assertEqual(response.status_code, expected_status)
        self.assertNotIn("detail", response.data)
        self.assertEqual(set(response.data.keys()), {"error"})
        self.assertEqual(
            set(response.data["error"].keys()), {"code", "message", "details"}
        )
        self.assertEqual(response.data["error"]["code"], expected_code)
        self.assertTrue(bool(response.data["error"]["message"]))
        self.assertIsInstance(response.data["error"]["details"], dict)

    def test_error_envelope_malformed_json_body(self):
        self.client.force_authenticate(user=self.req1)
        res = self.client.generic(
            "POST",
            "/api/v1/requests/",
            data="{malformed json",
            content_type="application/json",
        )
        self._assert_error_envelope(res, 400, "validation_error")

    def test_error_envelope_wrong_method_on_list_url(self):
        self.client.force_authenticate(user=self.req1)
        res = self.client.delete("/api/v1/requests/")
        self._assert_error_envelope(res, 405, "validation_error")

    def test_error_envelope_unsupported_content_type(self):
        self.client.force_authenticate(user=self.req1)
        res = self.client.generic(
            "POST",
            "/api/v1/requests/",
            data="plain text body",
            content_type="text/plain",
        )
        self._assert_error_envelope(res, 415, "validation_error")

    def test_error_envelope_unknown_api_v1_url(self):
        res = self.client.get("/api/v1/unknown-route-that-does-not-exist/")
        self._assert_error_envelope(res, 404, "not_found")


class OpenAPISchemaTests(SimpleTestCase):
    def test_attachments_post_and_subresource_list_schema_parameters(self):
        schema = SchemaGenerator().get_schema(request=None, public=True)
        paths = schema["paths"]
        schemas = schema["components"]["schemas"]

        attachments_path = paths["/api/v1/requests/{id}/attachments/"]
        post_content = attachments_path["post"]["requestBody"]["content"]
        self.assertEqual(set(post_content.keys()), {"multipart/form-data"})

        upload_schema = schemas["RequestAttachmentUploadRequest"]
        self.assertEqual(
            upload_schema["properties"]["file"],
            {"type": "string", "format": "binary"},
        )
        self.assertEqual(
            schemas["KindEnum"]["enum"],
            ["evidence", "before", "after"],
        )

        # Sub-resource GET endpoints expose their own per-resource filters and pagination
        expected_subresource_get = {
            "/api/v1/requests/{id}/history/": (
                {
                    "id",
                    "to_status",
                    "changed_by",
                    "created_after",
                    "created_before",
                    "search",
                    "ordering",
                    "page",
                },
                "#/components/schemas/PaginatedStatusHistoryList",
            ),
            "/api/v1/requests/{id}/attachments/": (
                {"id", "kind", "uploaded_by", "ordering", "page"},
                "#/components/schemas/PaginatedRequestAttachmentList",
            ),
            "/api/v1/requests/{id}/worklogs/": (
                {
                    "id",
                    "created_after",
                    "created_before",
                    "search",
                    "ordering",
                    "page",
                },
                "#/components/schemas/PaginatedWorkLogList",
            ),
            "/api/v1/requests/{id}/comments/": (
                {"id", "ordering", "page"},
                "#/components/schemas/PaginatedRequestCommentList",
            ),
        }
        for path_key, (expected_params, expected_ref) in expected_subresource_get.items():
            op = paths[path_key]["get"]
            actual_params = {p["name"] for p in op.get("parameters", [])}
            self.assertEqual(actual_params, expected_params)
            self.assertEqual(
                op["responses"]["200"]["content"]["application/json"]["schema"]["$ref"],
                expected_ref,
            )

        nested_detail_params = {
            "/api/v1/requests/{id}/attachments/{att_id}/": ["id", "att_id"],
            "/api/v1/requests/{id}/worklogs/{log_id}/": ["id", "log_id"],
            "/api/v1/requests/{id}/comments/{comment_id}/": ["id", "comment_id"],
        }

        # Every other route under /api/v1/requests/{id}/... has only its path parameter(s)
        for path_key, path_item in paths.items():
            if not path_key.startswith("/api/v1/requests/{id}/"):
                continue
            for method, operation in path_item.items():
                if not isinstance(operation, dict):
                    continue
                if method == "get" and path_key in expected_subresource_get:
                    continue
                expected_p = nested_detail_params.get(path_key, ["id"])
                param_names = [
                    p["name"] for p in operation.get("parameters", [])
                ]
                self.assertEqual(
                    sorted(param_names),
                    sorted(expected_p),
                    msg=f"Unexpected query params on {method.upper()} {path_key}: {param_names}",
                )

        # GET /api/v1/requests/ retains its list filter/search/ordering/page parameters
        list_param_names = {
            p["name"]
            for p in paths["/api/v1/requests/"]["get"].get("parameters", [])
        }
        self.assertTrue(
            {"status", "ordering", "search", "page", "priority"}.issubset(
                list_param_names
            )
        )

    @override_settings(DEBUG=True)
    def test_schema_endpoint_sets_no_store_header_when_debug_true(self):
        res = self.client.get("/api/schema/", HTTP_HOST="localhost")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.headers.get("Cache-Control"), "no-store")

    @override_settings(DEBUG=False)
    def test_schema_endpoint_omits_no_store_header_when_debug_false(self):
        res = self.client.get("/api/schema/", HTTP_HOST="localhost")
        self.assertEqual(res.status_code, 200)
        self.assertNotEqual(res.headers.get("Cache-Control"), "no-store")
