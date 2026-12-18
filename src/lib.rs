use axum::{
    extract::Path,
    http::StatusCode,
    routing::get,
    Json, Router,
};
use serde::{Deserialize, Serialize};
use utoipa::{OpenApi, ToSchema};

#[derive(Serialize, ToSchema)]
pub struct Account {
    pub id: u32,
    pub owner: String,
}

#[derive(Deserialize, ToSchema)]
pub struct NewAccount {
    pub owner: String,
}

#[utoipa::path(
    get,
    path = "/accounts",
    responses((status = 200, description = "All accounts", body = Vec<Account>))
)]
pub async fn list_accounts() -> Json<Vec<Account>> {
    Json(vec![Account { id: 1, owner: "alice".into() }])
}

#[utoipa::path(
    get,
    path = "/accounts/{id}",
    params(("id" = u32, Path, description = "Account id")),
    responses(
        (status = 200, description = "The account", body = Account),
        (status = 404, description = "Not found")
    )
)]
pub async fn get_account(Path(id): Path<u32>) -> Result<Json<Account>, StatusCode> {
    if id == 1 {
        Ok(Json(Account { id, owner: "alice".into() }))
    } else {
        Err(StatusCode::NOT_FOUND)
    }
}

#[utoipa::path(
    post,
    path = "/accounts",
    request_body = NewAccount,
    responses((status = 201, description = "Created", body = Account))
)]
pub async fn create_account(Json(new): Json<NewAccount>) -> (StatusCode, Json<Account>) {
    (StatusCode::CREATED, Json(Account { id: 2, owner: new.owner }))
}

#[utoipa::path(
    patch,
    path = "/accounts/{id}",
    params(("id" = u32, Path, description = "Account id")),
    request_body = NewAccount,
    responses((status = 200, description = "Updated", body = Account))
)]
pub async fn patch_account(Path(id): Path<u32>, Json(new): Json<NewAccount>) -> Json<Account> {
    Json(Account { id, owner: new.owner })
}

#[derive(OpenApi)]
#[openapi(
    paths(list_accounts, get_account, create_account, patch_account),
    components(schemas(Account, NewAccount))
)]
pub struct ApiDoc;

pub fn router() -> Router {
    Router::new()
        .route("/accounts", get(list_accounts).post(create_account))
        .route("/accounts/{id}", get(get_account).patch(patch_account))
}
