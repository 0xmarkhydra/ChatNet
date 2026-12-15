"""Normalize reviewed upstream files; no network requests or generated geography."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import zipfile

VERSION = "hdx-vnm-2026-12-08_ne-datahub-2026-12-10"
VN_SHA = "ef42287d4795e4a7ab13bf0ae214442445bf3ef641b8b5652de6510f95179024"
WORLD_SHA = "392a03db8aa3ba82c105852655620129b11182b95dfc34ef046827ea7d0e5b8c"
# HDX P-codes are different from Vietnamese government administrative codes.
PROVINCES = {
    "Cao Bằng": "04", "Điện Biên": "11", "Hà Nội": "01", "Hà Tĩnh": "42",
    "Lai Châu": "12", "Lạng Sơn": "20", "Nghệ An": "40", "Quảng Ninh": "22",
    "Sơn La": "14", "Thanh Hóa": "38", "Huế": "46", "An Giang": "91",
    "Bắc Ninh": "24", "Cà Mau": "96", "Cần Thơ": "92", "Đà Nẵng": "48",
    "Đắk Lắk": "66", "Đồng Nai": "75", "Đồng Tháp": "82", "Gia Lai": "52",
    "Hải Phòng": "31", "Hưng Yên": "33", "Khánh Hòa": "56", "Lâm Đồng": "68",
    "Lào Cai": "15", "Ninh Bình": "37", "Phú Thọ": "25", "Quảng Ngãi": "51",
    "Quảng Trị": "44", "Tây Ninh": "80", "Thái Nguyên": "19",
    "TP. Hồ Chí Minh": "79", "Tuyên Quang": "08", "Vĩnh Long": "86",
}


def checked(path, expected):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError(f"Unexpected source checksum: {path.name}")
    return raw


def feature(source, country, province=""):
    geom = source["geometry"]
    if geom["type"] not in ("Polygon", "MultiPolygon"):
        raise ValueError("Unsupported geometry")
    return {"type": "Feature", "properties": {
        "countryCode": country, "provinceCode": province}, "geometry": geom}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vietnam", type=Path)
    parser.add_argument("world", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    checked(args.vietnam, VN_SHA)
    world = json.loads(checked(args.world, WORLD_SHA))
    features = []
    countries = set()
    for f in world["features"]:
        code = f["properties"]["ISO3166-1-Alpha-2"]
        if code in ("-99", "VN", "CN-TW"):
            continue
        if len(code) != 2 or not code.isascii() or not code.isupper():
            raise ValueError(f"Unexpected ISO code {code}")
        if code in countries:
            raise ValueError(f"Duplicate country {code}")
        countries.add(code)
        features.append(feature(f, code))
    with zipfile.ZipFile(args.vietnam) as z:
        national = json.loads(z.read("vnm_admin0.geojson"))["features"]
        vietnam = [f for f in national if f["properties"]["adm0_pcode"] == "VNM"]
        if len(vietnam) != 1:
            raise ValueError("Expected one VNM national feature")
        features.append(feature(vietnam[0], "VN"))
        countries.add("VN")
        visited = set()
        for f in json.loads(z.read("vnm_admin1.geojson"))["features"]:
            if f["properties"]["adm0_pcode"] != "VNM":
                continue
            code = PROVINCES[f["properties"]["adm1_name"]]
            if code in visited:
                raise ValueError(f"Duplicate province {code}")
            visited.add(code)
            features.append(feature(f, "VN", code))
        if visited != set(PROVINCES.values()):
            raise ValueError("Incomplete province coverage")
    if len(countries) < 190:
        raise ValueError("Incomplete world coverage")
    doc = {"type": "FeatureCollection", "version": VERSION,
           "catalogVersion": "VN-2025-07-01", "features": features}
    raw = json.dumps(doc, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(gzip.compress(raw, compresslevel=9, mtime=0))
    print(f"{len(countries)} country codes, {len(visited)} provinces, "
          f"{len(raw)} bytes JSON, {args.output.stat().st_size} bytes gzip")
    print("Output SHA256:", hashlib.sha256(args.output.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
