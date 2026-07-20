import datetime
import unittest
from unittest.mock import patch

import app


class FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.executed = []

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, query, params=None):
        self.executed.append((query, params))

    def fetchone(self):
        return self.rows.pop(0) if self.rows else None

    def fetchall(self):
        rows = list(self.rows)
        self.rows.clear()
        return rows


class FakeConnection:
    def __init__(self, rows):
        self.cursor_instance = FakeCursor(rows)
        self.closed = False
        self.committed = False

    def cursor(self, *args, **kwargs):
        return self.cursor_instance

    def commit(self):
        self.committed = True

    def close(self):
        self.closed = True


class LicenseDateTests(unittest.TestCase):
    def test_license_is_valid_during_due_date(self):
        due_date = datetime.date(2026, 6, 10)
        license_data = {"data_expiracao": due_date}

        self.assertFalse(app.is_license_expired(license_data, today=due_date))
        self.assertEqual(app.license_days_remaining(license_data, today=due_date), 0)

    def test_license_expires_on_following_date(self):
        due_date = datetime.date(2026, 6, 10)
        license_data = {"data_expiracao": due_date}

        self.assertTrue(
            app.is_license_expired(
                license_data,
                today=datetime.date(2026, 6, 11),
            )
        )

    def test_stale_expired_status_does_not_block_due_date(self):
        license_data = {
            "status": "EXPIRADA",
            "plano": "MENSAL",
            "data_expiracao": datetime.date(2026, 6, 10),
        }
        with patch.object(app, "business_today", return_value=datetime.date(2026, 6, 10)):
            self.assertTrue(app.is_license_active(license_data))

    def test_validation_returns_end_of_due_date(self):
        license_data = {
            "status": "ATIVA",
            "plano": "MENSAL",
            "data_expiracao": datetime.date(2026, 6, 10),
        }
        connection = FakeConnection([license_data])
        with (
            app.app.test_request_context(
                "/api/validar",
                method="POST",
                json={"chave": "ABC", "hwid": "HW-1"},
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "business_today", return_value=datetime.date(2026, 6, 10)),
        ):
            response = app.api_validar.__wrapped__()
            payload = response.get_json()

        self.assertEqual(payload["status"], "sucesso")
        self.assertEqual(payload["data_expiracao"], "2026-06-10 23:59:59")
        self.assertEqual(payload["dias_restantes"], 0)
        self.assertTrue(connection.closed)

    def test_activation_keeps_existing_hardware_binding(self):
        license_data = {
            "status": "EXPIRADA",
            "plano": "MENSAL",
            "hardware_id": "HW-ORIGINAL",
            "data_expiracao": datetime.date(2026, 6, 10),
        }
        connection = FakeConnection([license_data])
        with (
            app.app.test_request_context(
                "/api/ativar",
                method="POST",
                json={"chave": "ABC", "hwid": "HW-OUTRO"},
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "business_today", return_value=datetime.date(2026, 6, 10)),
        ):
            response = app.api_ativar.__wrapped__()
            payload = response.get_json()

        self.assertEqual(payload["status"], "INVALIDA")
        self.assertFalse(connection.committed)
        self.assertTrue(connection.closed)


class StoreAndContractTests(unittest.TestCase):
    def test_store_identity_does_not_depend_only_on_email(self):
        first = app.normalize_store_uuid(None, "HW-A|12345678000190|loja@example.com")
        second = app.normalize_store_uuid(None, "HW-B|12345678000190|loja@example.com")

        self.assertNotEqual(first, second)
        self.assertEqual(
            first,
            app.normalize_store_uuid(None, "HW-A|12345678000190|loja@example.com"),
        )

    def test_contract_requires_all_six_confirmations(self):
        complete = {key: True for key in app.REQUIRED_CONTRACT_CONFIRMATIONS}
        incomplete = dict(complete)
        incomplete["responsabilidade_backups"] = False

        self.assertTrue(app.contract_confirmations_complete(complete))
        self.assertFalse(app.contract_confirmations_complete(incomplete))


class MultiProductApiTests(unittest.TestCase):
    def test_legacy_and_multi_product_routes_are_registered(self):
        rules = {rule.rule for rule in app.app.url_map.iter_rules()}

        self.assertIn("/api/validar", rules)
        self.assertIn("/api/ativar", rules)
        self.assertIn("/api/v1/auth/register", rules)
        self.assertIn("/api/v1/auth/login", rules)
        self.assertIn("/api/v1/auth/refresh", rules)
        self.assertIn("/api/v1/subscription/me", rules)
        self.assertIn("/api/v1/subscription/checkout", rules)
        self.assertIn("/api/v1/subscription/cancel", rules)
        self.assertIn("/api/v1/webhooks/mercado-pago", rules)
        self.assertIn("/auth/reset-password", rules)
        self.assertIn("/api/v1/prestador/backup/upload", rules)
        self.assertIn("/api/v1/prestador/backup/list", rules)
        self.assertIn("/api/v1/prestador/sync/status", rules)
        self.assertIn("/admin/products", rules)
        self.assertIn("/admin/prestador", rules)
        self.assertIn("/admin/prestador/users/<int:user_id>/delete", rules)
        self.assertIn(
            "/admin/prestador/subscriptions/<int:subscription_id>/update",
            rules,
        )
        self.assertIn("/admin/contracts/<int:contract_id>/delete", rules)

    def test_app_id_maps_to_separated_product_keys(self):
        self.assertEqual(app.app_id_to_product("gestupsystem-vehicles"), "vehicles")
        self.assertEqual(app.app_id_to_product("gestupsystem-prestador"), "prestador")
        self.assertIsNone(app.app_id_to_product("gestupsystem-desconhecido"))

    def test_access_token_round_trip_uses_product_key(self):
        token = app.create_access_token(123, "prestador")
        claims = app.decode_access_token(token)

        self.assertIsNotNone(claims)
        self.assertEqual(claims["sub"], "123")
        self.assertEqual(claims["product_key"], "prestador")
        self.assertIsNone(app.decode_access_token(token + "x"))

    def test_prestador_route_requires_bearer_token(self):
        with app.app.test_request_context(
            "/api/v1/prestador/backup/list",
            method="GET",
            headers={"X-App-Id": "gestupsystem-prestador"},
        ):
            response, status = app.api_v1_prestador_backup_list()
            payload = response.get_json()

        self.assertEqual(status, 401)
        self.assertFalse(payload["ok"])
        self.assertEqual(payload["error"], "access_token_required")

    def test_token_product_mismatch_is_rejected(self):
        token = app.create_access_token(123, "vehicles")
        with app.app.test_request_context(
            "/api/v1/prestador/backup/list",
            method="GET",
            headers={
                "X-App-Id": "gestupsystem-prestador",
                "Authorization": f"Bearer {token}",
            },
        ):
            response, status = app.api_v1_prestador_backup_list()
            payload = response.get_json()

        self.assertEqual(status, 403)
        self.assertEqual(payload["error"], "product_mismatch")

    def test_prestador_plan_features_are_exposed_by_plan(self):
        free = app.plan_features("prestador", "free")
        premium = app.plan_features("prestador", "premium")

        self.assertFalse(free["cloud_backup"])
        self.assertEqual(free["max_clients"], 5)
        self.assertEqual(free["max_orders"], 5)
        self.assertIsNone(app.plan_features("prestador", "pro")["max_clients"])
        self.assertIsNone(app.plan_features("prestador", "pro")["max_orders"])
        self.assertFalse(app.plan_features("prestador", "pro")["advanced_reports"])
        self.assertTrue(app.plan_features("prestador", "pro")["quote_calculator"])
        self.assertTrue(premium["priority_support"])
        self.assertTrue(premium["advanced_reports"])
        self.assertTrue(premium["advanced_attachments"])
        self.assertTrue(premium["csv_export"])
        self.assertEqual(app.plan_features("vehicles", "premium"), {})

    def test_mercado_pago_reference_identifies_product_user_and_plan(self):
        reference = app.mercado_pago_external_reference(
            42,
            "prestador",
            "premium_annual",
        )

        self.assertEqual(
            app.parse_mercado_pago_external_reference(reference),
            {
                "product_key": "prestador",
                "usuario_id": 42,
                "plan_code": "premium_annual",
            },
        )
        self.assertIsNone(
            app.parse_mercado_pago_external_reference("referencia-invalida")
        )

    def test_checkout_requires_mercado_pago_secret(self):
        token = app.create_access_token(123, "prestador")
        with (
            app.app.test_request_context(
                "/api/v1/subscription/checkout",
                method="POST",
                json={"plan": "pro_monthly"},
                headers={
                    "X-App-Id": "gestupsystem-prestador",
                    "Authorization": f"Bearer {token}",
                },
            ),
            patch.object(app, "MERCADO_PAGO_ACCESS_TOKEN", ""),
        ):
            response, status = app.api_v1_subscription_checkout()
            payload = response.get_json()

        self.assertEqual(status, 503)
        self.assertEqual(payload["error"], "mercado_pago_not_configured")

    def test_checkout_reuses_existing_pending_subscription(self):
        token = app.create_access_token(123, "prestador")
        user = {
            "id": 123,
            "name": "Teste",
            "email": "teste@example.com",
        }
        pending = {
            "id": 7,
            "mercado_pago_plan_code": "pro_monthly",
            "mercado_pago_subscription_id": "mp-pending-7",
            "manage_url": "https://mercadopago.example/checkout/7",
        }
        connection = FakeConnection([user, pending])
        with (
            app.app.test_request_context(
                "/api/v1/subscription/checkout",
                method="POST",
                json={"plan": "pro_monthly"},
                headers={
                    "X-App-Id": "gestupsystem-prestador",
                    "Authorization": f"Bearer {token}",
                },
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "MERCADO_PAGO_ACCESS_TOKEN", "test-token"),
            patch.object(app, "mercado_pago_request") as mercado_pago,
        ):
            response = app.api_v1_subscription_checkout()
            payload = response.get_json()

        self.assertTrue(payload["ok"])
        self.assertTrue(payload["reused"])
        self.assertEqual(
            payload["checkout_url"],
            "https://mercadopago.example/checkout/7",
        )
        self.assertTrue(connection.committed)
        mercado_pago.assert_not_called()
        executed_sql = "\n".join(
            str(query) for query, _ in connection.cursor_instance.executed
        )
        self.assertIn("FOR UPDATE", executed_sql)
        self.assertNotIn("INSERT INTO assinaturas", executed_sql)

    def test_checkout_cancels_other_pending_plan_before_creating_new_one(self):
        token = app.create_access_token(123, "prestador")
        user = {
            "id": 123,
            "name": "Teste",
            "email": "teste@example.com",
        }
        pending = {
            "id": 7,
            "mercado_pago_plan_code": "pro_monthly",
            "mercado_pago_subscription_id": "mp-pending-7",
            "manage_url": "https://mercadopago.example/checkout/7",
        }
        connection = FakeConnection([user, pending])
        with (
            app.app.test_request_context(
                "/api/v1/subscription/checkout",
                method="POST",
                json={"plan": "premium_monthly"},
                headers={
                    "X-App-Id": "gestupsystem-prestador",
                    "Authorization": f"Bearer {token}",
                },
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "MERCADO_PAGO_ACCESS_TOKEN", "test-token"),
            patch.object(
                app,
                "mercado_pago_request",
                side_effect=[
                    {"id": "mp-pending-7", "status": "cancelled"},
                    {
                        "id": "mp-new-8",
                        "init_point": "https://mercadopago.example/checkout/8",
                    },
                ],
            ) as mercado_pago,
        ):
            response = app.api_v1_subscription_checkout()
            payload = response.get_json()

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["subscription_id"], "mp-new-8")
        self.assertTrue(connection.committed)
        self.assertEqual(mercado_pago.call_count, 2)
        executed_sql = "\n".join(
            str(query) for query, _ in connection.cursor_instance.executed
        )
        self.assertIn("UPDATE assinaturas", executed_sql)
        self.assertIn("INSERT INTO assinaturas", executed_sql)

    def test_cancel_subscription_is_idempotent_without_open_subscription(self):
        token = app.create_access_token(123, "prestador")
        connection = FakeConnection([])
        user = {
            "id": 123,
            "name": "Teste",
            "email": "teste@example.com",
            "phone": None,
            "email_verified": True,
        }
        payload = {
            "ok": True,
            "subscription": {
                "plan": "free",
                "status": "canceled",
            },
        }
        with (
            app.app.test_request_context(
                "/api/v1/subscription/cancel",
                method="POST",
                headers={
                    "X-App-Id": "gestupsystem-prestador",
                    "Authorization": f"Bearer {token}",
                },
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "fetch_api_user", return_value=user),
            patch.object(app, "subscription_api_payload", return_value=payload),
        ):
            response = app.api_v1_subscription_cancel()
            response_payload = response.get_json()

        self.assertTrue(response_payload["ok"])
        self.assertTrue(response_payload["already_canceled"])
        self.assertTrue(connection.closed)

    def test_cancel_subscription_stops_mercado_pago_and_updates_database(self):
        token = app.create_access_token(123, "prestador")
        paid_until = datetime.datetime.now() + datetime.timedelta(days=20)
        connection = FakeConnection([
            {
                "id": 7,
                "plano": "pro",
                "status": "active",
                "data_fim": paid_until,
                "mercado_pago_plan_code": "pro_monthly",
                "mercado_pago_subscription_id": "mp-subscription-7",
            },
        ])
        user = {
            "id": 123,
            "name": "Teste",
            "email": "teste@example.com",
            "phone": None,
            "email_verified": True,
        }
        payload = {
            "ok": True,
            "subscription": {
                "plan": "pro",
                "status": "cancel_at_period_end",
                "expires_at": paid_until.isoformat(),
            },
        }
        with (
            app.app.test_request_context(
                "/api/v1/subscription/cancel",
                method="POST",
                headers={
                    "X-App-Id": "gestupsystem-prestador",
                    "Authorization": f"Bearer {token}",
                },
            ),
            patch.object(app, "get_db_connection", return_value=connection),
            patch.object(app, "fetch_api_user", return_value=user),
            patch.object(app, "subscription_api_payload", return_value=payload),
            patch.object(app, "mercado_pago_request") as mercado_pago,
            patch.object(app, "log_server_event"),
        ):
            response = app.api_v1_subscription_cancel()
            response_payload = response.get_json()

        self.assertTrue(response_payload["ok"])
        self.assertTrue(connection.committed)
        self.assertTrue(connection.closed)
        mercado_pago.assert_called_once_with(
            "PUT",
            "/preapproval/mp-subscription-7",
            {"status": "cancelled"},
        )
        executed_sql = "\n".join(
            str(query) for query, _ in connection.cursor_instance.executed
        )
        self.assertIn("UPDATE assinaturas", executed_sql)
        update_params = next(
            params
            for query, params in connection.cursor_instance.executed
            if "UPDATE assinaturas" in str(query)
        )
        self.assertEqual(update_params[0], "cancel_at_period_end")
        self.assertEqual(update_params[1], paid_until)

    def test_canceled_webhook_keeps_access_until_paid_period_ends(self):
        paid_until = datetime.datetime.now() + datetime.timedelta(days=20)
        current = {
            "id": 7,
            "usuario_id": 123,
            "product_key": "prestador",
            "plano": "pro",
            "status": "cancel_at_period_end",
            "data_fim": paid_until,
            "mercado_pago_plan_code": "pro_monthly",
            "mercado_pago_subscription_id": "mp-subscription-7",
        }
        updated = dict(current)
        connection = FakeConnection([current, updated])

        result = app.sync_mercado_pago_subscription(
            connection,
            {
                "id": "mp-subscription-7",
                "status": "cancelled",
                "external_reference": "gestup|prestador|123|pro_monthly",
            },
            payment_status="canceled",
        )

        update_params = connection.cursor_instance.executed[1][1]
        self.assertEqual(update_params[1], "cancel_at_period_end")
        self.assertEqual(update_params[2], paid_until)
        self.assertEqual(result["status"], "cancel_at_period_end")

    def test_admin_plan_and_status_validation(self):
        self.assertEqual(app.normalize_prestador_admin_plan("PRO"), "pro")
        self.assertEqual(
            app.normalize_prestador_admin_status("ACTIVE"),
            "active",
        )
        self.assertIsNone(app.normalize_prestador_admin_plan("enterprise"))
        self.assertIsNone(app.normalize_prestador_admin_status("unknown"))


if __name__ == "__main__":
    unittest.main()
