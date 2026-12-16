"""Offline selection logic. The caller supplies successful GETs and the reviewed paginator."""

import json
import re
from dataclasses import dataclass
from urllib.parse import parse_qsl, urlencode, urlsplit


APP = "6844800304"
AUTHORITY = "api.appstoreconnect.apple.com"
LINKS_PATH = f"/v1/apps/{APP}/relationships/buildUploads"
FIELDS = "cfBundleShortVersionString,cfBundleVersion,platform"
LOOKUP = ("0.15.4", "25", "IOS")
PAGE_SIZE = 10
MAX_PAGES = 2
MAX_IDS = PAGE_SIZE * MAX_PAGES


@dataclass(frozen=True)
class Observation:
    outcome: str
    stage: str
    http_status: int | None = None


class GetFailure(Exception):
    """A future GET adapter may pass the HTTP status only. No response text."""

    def __init__(self, status):
        super().__init__()
        self.status = status if type(status) is int and 100 <= status <= 599 else None


class Incomplete(Exception):
    pass


def require(condition):
    if not condition:
        raise Incomplete()


def numeric_parts(value):
    require(len(value) <= 64 and re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", value))
    return tuple(int(part) for part in value.split("."))


def inspect_upload_history(get, read_pages):
    """Return an observation of buildUploads. No output is an instruction to send an IPA."""
    stage = "linkage-before"

    def snapshot():
        pages = 0

        def get_page(path):
            nonlocal pages
            pages += 1
            require(pages <= MAX_PAGES)
            parts = urlsplit(path)
            require(not parts.scheme and not parts.netloc and not parts.fragment and parts.path == LINKS_PATH)
            query = parse_qsl(parts.query, keep_blank_values=True, strict_parsing=True)
            params = dict(query)
            require(len(params) == len(query) and set(params) <= {"limit", "cursor"})
            require("limit" not in params or params["limit"] == str(PAGE_SIZE))
            require(pages == 1 or bool(params.get("cursor")))
            doc = get(path)
            require(isinstance(doc, dict) and "errors" not in doc)
            total = doc["meta"]["paging"]["total"]
            require(type(total) is int and 0 <= total <= MAX_IDS)
            require(isinstance(doc["data"], list) and len(doc["data"]) <= PAGE_SIZE)
            return doc

        rows = read_pages(get_page, LINKS_PATH + f"?limit={PAGE_SIZE}")
        ids = []
        for row in rows:
            require(row["type"] == "buildUploads" and isinstance(row["id"], str))
            require(re.fullmatch(r"[A-Za-z0-9-]{1,80}", row["id"]))
            ids.append(row["id"])
        require(len(ids) == len(set(ids)) and len(ids) <= MAX_IDS)
        return frozenset(ids)

    try:
        before = snapshot()
        stage = "upload-detail"
        for receipt_id in sorted(before):
            path = "/v1/buildUploads/" + receipt_id
            selections = {"fields[buildUploads]": FIELDS}
            doc = get(path + "?" + urlencode(selections))
            require(isinstance(doc, dict) and "errors" not in doc)
            row = doc["data"]
            require(row["type"] == "buildUploads" and row["id"] == receipt_id)
            self_link = urlsplit(doc["links"]["self"])
            require(self_link.scheme == "https" and self_link.netloc == AUTHORITY)
            require(self_link.path == path and not self_link.fragment)
            require(not self_link.query or parse_qsl(self_link.query, strict_parsing=True) == list(selections.items()))
            attrs = row["attributes"]
            identity = (attrs["cfBundleShortVersionString"], attrs["cfBundleVersion"], attrs["platform"])
            require(all(isinstance(value, str) and value.strip() for value in identity))
            require(identity[2] in {"IOS", "MAC_OS", "TV_OS", "VISION_OS"})
            if identity == LOOKUP:
                return Observation("match-observed", stage)
            if identity[2] == LOOKUP[2]:
                marketing = numeric_parts(identity[0])
                require(len(marketing) == 3)
                if marketing == numeric_parts(LOOKUP[0]):
                    build = (numeric_parts(identity[1]) + (0, 0))[:3]
                    if build == (numeric_parts(LOOKUP[1]) + (0, 0))[:3]:
                        return Observation("possible-equivalent", stage)
        stage = "linkage-after"
        require(snapshot() == before)
        return Observation("no-match-observed", stage)
    except GetFailure as error:
        return Observation("undetermined", stage, error.status)
    except Exception:
        # Includes the baseline paginator's fail-closed validation and adapter failures.
        return Observation("undetermined", stage)


def unknown_error_shape(content_type, bounded_body):
    """Extra fixed diagnostic for a previously unclassified error. Never return a server value."""
    if not isinstance(content_type, str) or "json" not in content_type.lower():
        return "non-json-media-type"
    if not isinstance(bounded_body, bytes) or len(bounded_body) > 32768:
        return "size-or-type-limit"
    try:
        doc = json.loads(bounded_body)
    except (ValueError, TypeError, RecursionError):
        return "invalid-json"
    if not isinstance(doc, dict):
        return "missing-errors"
    errors = doc.get("errors")
    if not isinstance(errors, list) or not 1 <= len(errors) <= 32:
        return "missing-errors"
    if not all(isinstance(item, dict) and isinstance(item.get("code"), str) and item["code"] for item in errors):
        return "missing-code"
    return "code-present-unmapped"
