# Travel geography snapshot

The bundled gzip contains real WGS84 polygons for 34 Vietnamese provincial-level units and 237 ISO alpha-2 country/territory codes. Version: `hdx-vnm-2026-12-08_ne-datahub-2026-12-10`. It is used only to classify published check-ins, not as a political map or legal boundary determination.

## Attribution and provenance

- Viet Nam — Subnational Administrative Boundaries (COD-AB), General Statistics Office of Vietnam (GSO), OCHA ROAP/FISS and Humanitarian Data Exchange (HDX), resource last modified 2026-12-08. License: Creative Commons Attribution for Intergovernmental Organisations (CC BY-IGO), as reported by the HDX dataset metadata. Dataset: https://data.humdata.org/dataset/cod-ab-vnm . Original GeoJSON ZIP: https://data.humdata.org/dataset/3cb544a9-9d04-4f54-94e2-93230efd8ceb/resource/cbba8fa0-277c-483e-a0eb-41f01519318d/download/vnm_admin_boundaries.geojson.zip . SHA256: ef42287d4795e4a7ab13bf0ae214442445bf3ef641b8b5652de6510f95179024 .
- Natural Earth, 1:10m Admin 0 Countries, converted by datasets/geo-countries (public domain/PDDL); https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-admin-0-countries/ and https://datahub.io/core/geo-countries . Original GeoJSON: https://datahub.io/core/geo-countries/r/countries.geojson (retrieved 2026-12-10). SHA256: 392a03db8aa3ba82c105852655620129b11182b95dfc34ef046827ea7d0e5b8c .
- Normalization: map HDX province names to Vietnamese administrative codes from Decision 19/2025/QD-TTg, retain polygon geometries, strip unused properties, use Vietnam national polygon from the same HDX dataset, omit features not assigned a standard country code. Do not interpret omitted areas or overlap resolution as a statement about sovereignty. Unresolved coordinates are reported as partial coverage. Country counts use ISO country/territory codes, not a count of UN member states.
- Bundled gzip SHA256: d73aed1995cbd1ce875557d90671885c69a31ea8bd6b0d0a4e645c5325218ff1 .

The boundaries, names and designations shown do not imply endorsement or acceptance by the United Nations. Neither source endorses this product. Natural Earth data is generalized, especially along coasts; client GPS is not attested and may be inaccurate.

## Rebuild

From backend, run `python3 scripts/build_travel_boundaries.py <vietnam-zip> <world-geojson> cmd/feed/traveldata/boundaries.geojson.gz`. It validates upstream checksums and all 34 province mappings. On updates, review source metadata, terms, mapping, and geometry; explicitly update version/checksums and tests. Run the full Go suite and real-coordinate test before release. Keep original downloads out of Git.

The Feed service loads the embedded snapshot by default. For reviewed replacement data, set TRAVEL_BOUNDARIES_PATH to a read-only normalized JSON or JSON.gz file. An invalid override fails closed for geographic stats only. Do not change source versions mid-rolling deployment without coordinating the snapshot. Refresh on actual administrative boundary changes.
