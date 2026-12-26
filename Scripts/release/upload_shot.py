import asc, hashlib, pathlib, urllib.request, sys

# Adds one screenshot to the App Store version named in ../../VERSION (en-US).
# This changes the listing in App Store Connect, so it needs CONFIRM=1.
import os
if os.environ.get("CONFIRM") != "1":
    sys.exit("usage: CONFIRM=1 python3 upload_shot.py <2880x1800.png>")
APP = "6786227263"
VERSION_NAME = (pathlib.Path(__file__).parents[2] / "VERSION").read_text().split()[0]

def find(path, what):
    st, r = asc.call("GET", path)
    found = r.get("data", []) if isinstance(r, dict) else []
    if len(found) != 1:
        sys.exit(f"expected one {what}, App Store Connect has {len(found)}")
    return found[0]["id"]

VID = find(f"/v1/apps/{APP}/appStoreVersions?filter[versionString]={VERSION_NAME}&filter[platform]=MAC_OS",
           f"macOS version named {VERSION_NAME}")
VLOC = find(f"/v1/appStoreVersions/{VID}/appStoreVersionLocalizations?filter[locale]=en-US", "en-US localization")
FILE = sys.argv[1] if len(sys.argv) > 1 else "appstore_screenshot_1.png"
data = open(FILE, "rb").read()
size = len(data)
print("file:", FILE, "size:", size)

# 1. find or create APP_DESKTOP screenshot set
st, r = asc.call("GET", f"/v1/appStoreVersionLocalizations/{VLOC}/appScreenshotSets")
setid = next((s["id"] for s in r.get("data", []) if s["attributes"].get("screenshotDisplayType") == "APP_DESKTOP"), None)
if not setid:
    st, r = asc.call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
        "attributes": {"screenshotDisplayType": "APP_DESKTOP"},
        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": VLOC}}}}})
    if "errors" in r: print("set create FAILED:", r["errors"]); sys.exit(1)
    setid = r["data"]["id"]
print("screenshot set:", setid)

# 2. reserve the screenshot
st, r = asc.call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
    "attributes": {"fileName": pathlib.Path(FILE).name, "fileSize": size},
    "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": setid}}}}})
if "errors" in r: print("reserve FAILED:", r["errors"]); sys.exit(1)
shotid = r["data"]["id"]
ops = r["data"]["attributes"]["uploadOperations"]
print("reserved:", shotid, "| upload ops:", len(ops))

# 3. upload the bytes per operation
for op in ops:
    chunk = data[op["offset"]:op["offset"] + op["length"]]
    req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
    for h in op.get("requestHeaders", []):
        req.add_header(h["name"], h["value"])
    with urllib.request.urlopen(req) as resp:
        pass
print("uploaded", size, "bytes")

# 4. commit
md5 = hashlib.md5(data).hexdigest()
st, r = asc.call("PATCH", f"/v1/appScreenshots/{shotid}", {"data": {"type": "appScreenshots", "id": shotid,
    "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})
print("commit:", st, r.get("errors") if isinstance(r, dict) and r.get("errors") else "OK ✓")
