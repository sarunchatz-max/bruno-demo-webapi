# bruno-demo-webapi

Tiny Rust (axum + utoipa) API used to demo the "every API needs a Bruno request" CI check.

- `cargo run --bin openapi-dump` prints the OpenAPI spec generated from code.
- `.github/workflows/bruno-coverage.yml` fails a PR when an `operationId` has no matching
  `.bru` request in `bruno-demo-collections/demo-webapi/`.
- `.bruno-baseline` lists legacy `operationId`s that are exempt (ratchet). Keep it empty for new services.
