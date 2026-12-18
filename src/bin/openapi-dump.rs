use utoipa::OpenApi;

fn main() {
    println!("{}", demo_webapi::ApiDoc::openapi().to_pretty_json().unwrap());
}
