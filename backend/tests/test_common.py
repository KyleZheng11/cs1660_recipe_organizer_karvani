"""Optional unit tests for the pure logic (validation, filters, AI output parsing).
Not part of CI and not needed to deploy:  cd backend && python -m pytest

If boto3 is not installed, a tiny stand-in lets the module-level clients in common.py import."""
import os
import sys
import types
import unittest

try:
    import boto3  # noqa: F401
except ImportError:
    boto3 = types.ModuleType("boto3")
    boto3.client = lambda *args, **kwargs: None
    boto3.resource = lambda *args, **kwargs: types.SimpleNamespace(Table=lambda name: None)
    botocore = types.ModuleType("botocore")
    exceptions = types.ModuleType("botocore.exceptions")
    exceptions.ClientError = type("ClientError", (Exception,), {})
    sys.modules.update({"boto3": boto3, "botocore": botocore, "botocore.exceptions": exceptions})

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from app import common as c  # noqa: E402
from app import assistant  # noqa: E402


class ValidateRecipe(unittest.TestCase):
    def test_accepts_strings_and_objects(self):
        out = c.validate_recipe({
            "title": " Pasta ",
            "ingredients": ["2 cloves garlic", {"name": "spaghetti", "quantity": 200, "unit": "g"}],
            "steps": ["Boil", {"description": "Toss"}],
            "servings": 2,
        })
        self.assertEqual(out["title"], "Pasta")
        self.assertEqual(out["ingredients"][0], {"name": "2 cloves garlic"})
        self.assertEqual(out["steps"][1], {"order": 2, "description": "Toss"})
        self.assertEqual(out["ingredients"][1], {"name": "spaghetti", "quantity": "200", "unit": "g"})

    def test_rejects_bad_input(self):
        good = {"title": "x", "ingredients": ["a"], "steps": ["b"]}
        for change in ({"title": ""}, {"ingredients": []}, {"steps": "no"},
                       {"ingredients": ["a"] * 51}, {"servings": 0}, {"servings": True}):
            with self.assertRaises(c.ApiError) as ctx:
                c.validate_recipe({**good, **change})
            self.assertEqual(ctx.exception.status, 400)

    def test_search_text(self):
        fields = c.validate_recipe({"title": "Tikka", "ingredients": ["Chicken", "Yogurt"], "steps": ["go"]})
        self.assertEqual(c.search_text(fields), "tikka chicken yogurt")


class FrontendContract(unittest.TestCase):
    def test_form_payload_from_the_frontend(self):
        # exactly what RecipeForm.jsx sends, including empty quantity and unit strings
        out = c.validate_recipe({
            "title": "Lemon chickpea stew", "servings": 4,
            "ingredients": [{"name": "chickpeas", "quantity": "2", "unit": "cans"},
                            {"name": "salt", "quantity": "", "unit": ""}],
            "steps": [{"description": "Drain and rinse."}],
        })
        self.assertEqual(out["ingredients"][1], {"name": "salt"})
        self.assertEqual(out["steps"], [{"order": 1, "description": "Drain and rinse."}])


class Filters(unittest.TestCase):
    def test_valid(self):
        f = c.parse_filters({"cuisine": "italian", "difficulty": "EASY", "maxMinutes": "30", "q": " Garlic "})
        self.assertEqual((f["cuisine"], f["difficulty"], f["maxMinutes"], f["q"]), ("Italian", "Easy", 30, "garlic"))

    def test_invalid(self):
        for params in ({"cuisine": "klingon"}, {"difficulty": "x"}, {"maxMinutes": "abc"}, {"maxMinutes": "0"}):
            with self.assertRaises(c.ApiError):
                c.parse_filters(params)


class AiOutput(unittest.TestCase):
    def test_extracts_json_from_fenced_text(self):
        text = 'Sure!\n```json\n{"cuisine": "italian", "difficulty": "easy", "totalMinutes": "25", "summary": "Good."}\n```'
        labels = c.validate_ai_labels(c.extract_json_object(text))
        self.assertEqual(labels, {"cuisine": "Italian", "difficulty": "Easy", "totalMinutes": 25, "summary": "Good."})

    def test_rejects_bad_labels(self):
        for data in ({"cuisine": "Martian", "difficulty": "Easy", "totalMinutes": 5, "summary": "x"},
                     {"cuisine": "Thai", "difficulty": "Easy", "totalMinutes": 0, "summary": "x"},
                     {"cuisine": "Thai", "difficulty": "Easy", "totalMinutes": 5, "summary": " "}):
            with self.assertRaises(ValueError):
                c.validate_ai_labels(data)

    def test_summary_is_truncated(self):
        data = {"cuisine": "Thai", "difficulty": "Hard", "totalMinutes": 90, "summary": "x" * 500}
        self.assertEqual(len(c.validate_ai_labels(data)["summary"]), c.SUMMARY_MAX_CHARS)

    def test_no_json(self):
        with self.assertRaises(ValueError):
            c.extract_json_object("no braces here")


class History(unittest.TestCase):
    def test_shape(self):
        raw = [{"role": "assistant", "text": "hi"}, {"role": "user", "text": "q1"},
               {"role": "assistant", "text": "a1"}, {"role": "user", "text": "unanswered"}]
        out = assistant.clean_history(raw)
        self.assertEqual([m["role"] for m in out], ["user", "assistant"])

    def test_frontend_contract_uses_content(self):
        raw = [{"role": "user", "content": "q1"}, {"role": "assistant", "content": "a1"}]
        out = assistant.clean_history(raw)
        self.assertEqual(out[0]["content"], [{"text": "q1"}])
        self.assertEqual(len(out), 2)

    def test_garbage(self):
        self.assertEqual(assistant.clean_history("nope"), [])
        self.assertEqual(assistant.clean_history([None, {"role": "x", "text": "y"}]), [])


class Auth(unittest.TestCase):
    def test_user_id_comes_from_verified_claims_only(self):
        event = {"requestContext": {"authorizer": {"claims": {"sub": "abc"}}}, "body": '{"userId": "evil"}'}
        self.assertEqual(c.get_user_id(event), "abc")

    def test_missing_claims_is_401(self):
        for event in ({"requestContext": {}}, {}, {"requestContext": {"authorizer": {"claims": {}}}}):
            with self.assertRaises(c.ApiError) as ctx:
                c.get_user_id(event)
            self.assertEqual(ctx.exception.status, 401)

    def test_route_key(self):
        self.assertEqual(c.route_key({"httpMethod": "GET", "resource": "/recipes/{id}"}), "GET /recipes/{id}")


class Responses(unittest.TestCase):
    def test_cors_header_on_every_response(self):
        self.assertEqual(c.respond(200, {"ok": True})["headers"]["Access-Control-Allow-Origin"], "*")
        self.assertEqual(c.respond(204)["headers"]["Access-Control-Allow-Origin"], "*")


if __name__ == "__main__":
    unittest.main()
