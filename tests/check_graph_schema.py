"""Check the policy files against Microsoft Graph's published v1.0 definitions: every name, type and allowed value.

    python tests/check_graph_schema.py    (downloads about 2 MB from graph.microsoft.com, no sign-in)
"""
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as ElementTree
from pathlib import Path

EDM = "{http://docs.oasis-open.org/odata/ns/edm}"
POLICIES = Path(__file__).resolve().parent.parent / "policies"
FILES = {"compliance-windows.json": "microsoft.graph.windows10CompliancePolicy",
         "compliance-macos.json": "microsoft.graph.macOSCompliancePolicy",
         "conditional-access-compliant-device.json": "microsoft.graph.conditionalAccessPolicy"}
SIMPLE = {"Edm.Boolean": bool, "Edm.Int32": int, "Edm.String": str}


class Schema:
    def __init__(self, xml):
        self.types, self.enums, self.alias = {}, {}, {}
        for schema in ElementTree.fromstring(xml).iter(EDM + "Schema"):
            self.alias[schema.get("Alias")] = schema.get("Namespace")
            for item in schema:
                name = f"{schema.get('Namespace')}.{item.get('Name')}"
                if item.tag in (EDM + "EntityType", EDM + "ComplexType"):
                    self.types[name] = item
                elif item.tag == EDM + "EnumType":
                    self.enums[name] = {m.get("Name") for m in item.iter(EDM + "Member")}

    def full(self, name):
        prefix, _, last = name.rpartition(".")
        return f"{self.alias.get(prefix, prefix)}.{last}"

    def properties(self, name):
        item = self.types[self.full(name)]
        found = self.properties(item.get("BaseType")) if item.get("BaseType") else {}
        found.update({p.get("Name"): p.get("Type") for p in item if p.tag in (EDM + "Property", EDM + "NavigationProperty")})
        return found

    def problems(self, value, kind, path):
        many = re.fullmatch(r"Collection\((.*)\)", kind)
        if many:
            if not isinstance(value, list):
                yield f"{path}: expected a list"
                return
            for i, item in enumerate(value):
                yield from self.problems(item, many[1], f"{path}[{i}]")
        elif kind.startswith("Edm."):
            if type(value) is not SIMPLE.get(kind):
                yield f"{path}: {value!r} is not {kind}"
        elif self.full(kind) in self.enums:
            if value not in self.enums[self.full(kind)]:
                yield f"{path}: {value!r} is not an allowed value"
        else:
            known = self.properties(kind)
            for name, item in value.items():
                if name == "@odata.type":
                    continue
                if name in known:
                    yield from self.problems(item, known[name], f"{path}.{name}")
                else:
                    yield f"{path}: {kind} has no {name}"


def main():
    with urllib.request.urlopen("https://graph.microsoft.com/v1.0/$metadata", timeout=60) as response:
        schema = Schema(response.read())
    wrong = {"bitLockerEnabled": "yes", "noSuchSetting": True, "scheduledActionsForRule": [{"scheduledActionConfigurations": [{"actionType": "explode"}]}]}
    if len(list(schema.problems(wrong, FILES["compliance-windows.json"], "self-test"))) != 3:
        sys.exit("self-test failed: known mistakes were not found")
    found = []
    for file, kind in FILES.items():
        policy = json.loads((POLICIES / file).read_text(encoding="utf-8-sig"))
        if policy.get("@odata.type", f"#{kind}") != f"#{kind}":
            found.append(f"{file}: wrong @odata.type")
        found += schema.problems(policy, kind, file)
    print("\n".join(found) or f"{len(FILES)} policy files match the published definitions")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
