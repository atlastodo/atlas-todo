use std::collections::HashMap;

use atlas_client::session::ConnectOptions;
use atlas_client::testing::FakeServer;
use atlas_core::EntityKind;
use atlas_todo_cli::{run, usage_text, Io};
use atlas_todo_rules::client::TodoClient;
use serde_json::{json, Value};

fn run_cli(server: &FakeServer, argv: &[&str]) -> (i32, String, Vec<String>) {
    let args: Vec<String> = argv.iter().map(|s| (*s).to_owned()).collect();
    let env: HashMap<String, String> = [
        ("ATLAS_URL", "http://atlas.test".to_owned()),
        ("ATLAS_TOKEN", server.token_string()),
        ("ATLAS_TZ", "Europe/Copenhagen".to_owned()),
    ]
    .into_iter()
    .map(|(k, v)| (k.to_owned(), v))
    .collect();
    let mut out = Vec::new();
    let mut err = Vec::new();
    let connect = |mut opts: ConnectOptions| {
        opts.transport = Some(server.transport());
        TodoClient::connect(opts)
    };
    let code = {
        let mut push_out = |t: &str| out.push(t.to_owned());
        let mut push_err = |t: &str| err.push(t.to_owned());
        let mut io = Io {
            env,
            stdout: &mut push_out,
            stderr: &mut push_err,
            connect: Some(&connect),
            stdin: None,
        };
        run(&args, &mut io)
    };
    (code, out.join("\n"), err)
}

#[test]
fn json_null_and_empty_project_clear_fields() {
    let server = FakeServer::new();
    // Seed a project.
    let mut opts = ConnectOptions::new("http://atlas.test", &server.token_string());
    opts.transport = Some(server.transport());
    let mut seed = TodoClient::connect(opts).unwrap();
    let proj_id = seed.session_mut().store.new_entity_id();
    seed.session_mut()
        .store
        .set(EntityKind::Project, &proj_id, "name", json!("Home"));
    seed.session_mut()
        .store
        .set(EntityKind::Project, &proj_id, "kind", json!("project"));
    seed.push().unwrap();

    // Create a task with both a project and a due date.
    let (code, stdout, stderr) = run_cli(
        &server,
        &[
            "tasks",
            "add",
            "--title",
            "Clearable",
            "--project",
            "Home",
            "--due",
            "2026-11-02",
        ],
    );
    assert_eq!(code, 0, "stderr: {stderr:?}");
    let created: Value = serde_json::from_str(&stdout).unwrap();
    let id = created["id"].as_str().unwrap().to_owned();
    assert_eq!(created["project_id"], json!(proj_id));
    assert!(created["due_at"].is_number());

    // `--json '{"project": null, "due": null}'` must explicitly clear both fields.
    let (code, stdout, stderr) = run_cli(
        &server,
        &[
            "tasks",
            "update",
            &id,
            "--json",
            r#"{"project": null, "due": null}"#,
        ],
    );
    assert_eq!(code, 0, "stderr: {stderr:?}");
    let cleared: Value = serde_json::from_str(&stdout).unwrap();
    assert_eq!(cleared["project_id"], Value::Null);
    assert_eq!(cleared["project_name"], Value::Null);
    assert_eq!(cleared["due_at"], Value::Null);

    // Move back into Home, then clear with `--project ""`.
    let (code, _, stderr) = run_cli(&server, &["tasks", "update", &id, "--project", "Home"]);
    assert_eq!(code, 0, "stderr: {stderr:?}");

    let (code, stdout, stderr) = run_cli(&server, &["tasks", "update", &id, "--project", ""]);
    assert_eq!(code, 0, "stderr: {stderr:?}");
    let cleared_flag: Value = serde_json::from_str(&stdout).unwrap();
    assert_eq!(cleared_flag["project_id"], Value::Null);
    assert_eq!(cleared_flag["project_name"], Value::Null);
}

#[test]
fn usage_documents_json_stdin() {
    let text = usage_text();
    assert!(text.contains("--json"));
    assert!(text.contains("stdin"));
}
