//! `TodoClient` against the fake server, as the TypeScript client's tests ran it up to 0.1.

use atlas_client::session::ConnectOptions;
use atlas_client::testing::{FakeServer, USER_ID};
use atlas_client::zoned::resolve_time_zone;
use atlas_core::EntityKind;
use atlas_todo_rules::client::{CreateTask, Deleted, TaskQuery, TaskStatus, TodoClient};
use atlas_todo_rules::rules::dates::parse_due;
use atlas_todo_rules::rules::task::{create_task, CreateTaskInput};
use serde_json::{json, Value};

const TZ: &str = "Europe/Copenhagen";

fn connect(server: &FakeServer) -> TodoClient {
    let mut opts = ConnectOptions::new("http://atlas.test/", &server.token_string());
    opts.transport = Some(server.transport());
    opts.time_zone = Some(TZ.into());
    TodoClient::connect(opts).expect("connects")
}

/// Another device of the account, writing as the app does.
fn app_project(app: &mut TodoClient, name: &str) -> String {
    let store = &mut app.session_mut().store;
    let id = store.new_entity_id();
    for (field, value) in [
        ("name", json!(name)),
        ("color", json!("")),
        ("icon", json!("")),
        ("kind", json!("project")),
        ("parent_id", Value::Null),
        ("sort_order", json!(0)),
        ("owner_id", json!(USER_ID)),
    ] {
        store.set(EntityKind::Project, &id, field, value);
    }
    id
}

fn app_task(app: &mut TodoClient, input: CreateTaskInput) -> String {
    let tz = resolve_time_zone(Some(TZ));
    create_task(
        &mut app.session_mut().store,
        &input,
        None,
        &tz,
        1_700_000_000_000,
    )
}

fn titles(tasks: &[atlas_todo_rules::client::TaskView]) -> Vec<String> {
    tasks.iter().map(|t| t.task.title.clone()).collect()
}

#[test]
fn creates_a_task_the_server_only_holds_as_ciphertext() {
    let server = FakeServer::new();
    let mut atlas = connect(&server);
    let task = atlas
        .create_task(CreateTask {
            title: "Water the plants".into(),
            priority: Some(json!(2)),
            ..CreateTask::default()
        })
        .unwrap();
    assert_eq!(
        (
            task.task.title.as_str(),
            task.task.priority,
            task.task.is_completed
        ),
        ("Water the plants", 2, false)
    );
    let raw = serde_json::to_string(&server.state.lock().unwrap().ops).unwrap();
    assert!(!raw.contains("Water the plants"));
    let other = connect(&server);
    assert_eq!(
        other.task(&task.task.id).unwrap().task.title,
        "Water the plants"
    );
}

#[test]
fn lists_filters_updates_and_completes() {
    let server = FakeServer::new();
    let mut app = connect(&server);
    let work = app_project(&mut app, "Work");
    app_task(
        &mut app,
        CreateTaskInput {
            title: "Ship it".into(),
            project_id: Some(work.clone()),
            priority: Some(1),
            ..Default::default()
        },
    );
    app_task(
        &mut app,
        CreateTaskInput {
            title: "Buy milk".into(),
            ..Default::default()
        },
    );
    app.session_mut().push().unwrap();

    let mut atlas = connect(&server);
    assert_eq!(
        atlas
            .projects()
            .iter()
            .map(|p| p.name.clone())
            .collect::<Vec<_>>(),
        ["Work"]
    );
    let mut all = titles(&atlas.tasks(&TaskQuery::default()).unwrap());
    all.sort();
    assert_eq!(all, ["Buy milk", "Ship it"]);
    let ship = atlas
        .tasks(&TaskQuery {
            project: Some("work".into()),
            ..Default::default()
        })
        .unwrap()
        .remove(0);
    assert_eq!(ship.project_name.as_deref(), Some("Work"));
    assert_eq!(
        titles(
            &atlas
                .tasks(&TaskQuery {
                    filter: Some("p1".into()),
                    ..Default::default()
                })
                .unwrap()
        ),
        ["Ship it"]
    );
    assert_eq!(
        titles(
            &atlas
                .tasks(&TaskQuery {
                    search: Some("MILK".into()),
                    ..Default::default()
                })
                .unwrap()
        ),
        ["Buy milk"]
    );
    let err = atlas
        .tasks(&TaskQuery {
            project: Some("Nope".into()),
            ..Default::default()
        })
        .unwrap_err();
    assert!(
        matches!(err, atlas_client::Error::Atlas { ref code, .. } if code == "unknown_project")
    );
    let err = atlas
        .tasks(&TaskQuery {
            filter: Some("(p1".into()),
            ..Default::default()
        })
        .unwrap_err();
    assert_eq!(err.to_string(), "expected ')' (at 3)");

    let updated = atlas
        .update_task(
            &ship.task.id,
            vec![
                ("notes".into(), json!("friday")),
                ("priority".into(), json!(3)),
            ],
        )
        .unwrap();
    assert_eq!(
        (updated.task.notes.as_str(), updated.task.priority),
        ("friday", 3)
    );

    let done = atlas.complete_task(&ship.task.id).unwrap();
    assert!(done.task.task.is_completed);
    assert!(done.next.is_none());
    assert_eq!(
        titles(&atlas.tasks(&TaskQuery::default()).unwrap()),
        ["Buy milk"]
    );
    assert_eq!(
        titles(
            &atlas
                .tasks(&TaskQuery {
                    status: Some(TaskStatus::Completed),
                    ..Default::default()
                })
                .unwrap()
        ),
        ["Ship it"]
    );

    app.session_mut().sync_now().unwrap();
    let fields = app
        .session()
        .store
        .get(EntityKind::Task, &ship.task.id)
        .unwrap();
    assert_eq!(
        (fields["is_completed"].clone(), fields["notes"].clone()),
        (json!(true), json!("friday"))
    );
    // The activity of the completion names this account.
    assert!(app
        .session()
        .store
        .list(EntityKind::Activity)
        .iter()
        .any(|a| a.fields["to"] == "completed" && a.fields["actor_id"] == USER_ID));
}

#[test]
fn completing_a_recurring_task_spawns_the_next_occurrence() {
    let server = FakeServer::new();
    let mut atlas = connect(&server);
    let tz = resolve_time_zone(Some(TZ));
    let due = parse_due(&json!("2026-10-13"), &tz, 0).unwrap().unwrap();
    let task = atlas
        .create_task(CreateTask {
            title: "Stand-up".into(),
            due_at: Some(due),
            recurrence: Some("FREQ=DAILY".into()),
            ..Default::default()
        })
        .unwrap();
    let done = atlas.complete_task(&task.task.id).unwrap();
    let next = done.next.unwrap();
    assert_eq!(next.task.title, "Stand-up");
    assert_eq!(next.task.recurrence.as_deref(), Some("FREQ=DAILY"));
    assert!(!next.task.is_completed);
    assert!(next.task.due_ms().unwrap() > due);
    // Completing again is a no-op; reopening does not spawn.
    assert!(atlas.complete_task(&task.task.id).unwrap().next.is_none());
    assert!(atlas.reopen_task(&task.task.id).unwrap().next.is_none());
}

#[test]
fn quick_adds_with_the_apps_syntax() {
    let server = FakeServer::new();
    let mut app = connect(&server);
    app_project(&mut app, "Home");
    app.session_mut().push().unwrap();
    let mut atlas = connect(&server);
    let task = atlas.quick_add("Pay rent tomorrow #Home p1").unwrap();
    assert_eq!(
        (
            task.task.title.as_str(),
            task.task.priority,
            task.project_name.as_deref()
        ),
        ("Pay rent", 1, Some("Home"))
    );
    assert!(task.task.due_at.is_some());
}

#[test]
fn reports_what_changed_since_a_cursor() {
    let server = FakeServer::new();
    let mut app = connect(&server);
    let done = app_task(
        &mut app,
        CreateTaskInput {
            title: "Will be done".into(),
            ..Default::default()
        },
    );
    let edit = app_task(
        &mut app,
        CreateTaskInput {
            title: "Will be edited".into(),
            ..Default::default()
        },
    );
    let gone = app_task(
        &mut app,
        CreateTaskInput {
            title: "Will be trashed".into(),
            ..Default::default()
        },
    );
    app.session_mut().push().unwrap();

    let mut atlas = connect(&server);
    let since = atlas.cursor();
    let none = atlas.changes(since).unwrap();
    assert!(
        none.created.is_empty()
            && none.updated.is_empty()
            && none.completed.is_empty()
            && none.deleted.is_empty()
    );

    let new = app_task(
        &mut app,
        CreateTaskInput {
            title: "Brand new".into(),
            ..Default::default()
        },
    );
    let store = &mut app.session_mut().store;
    store.set(EntityKind::Task, &done, "is_completed", json!(true));
    store.set(EntityKind::Task, &edit, "title", json!("Was edited"));
    store.set(
        EntityKind::Task,
        &gone,
        "deleted_at",
        json!(1_700_000_000_000i64),
    );
    app.session_mut().push().unwrap();

    let changes = atlas.changes(since).unwrap();
    let ids = |v: &[atlas_todo_rules::client::TaskView]| {
        v.iter().map(|t| t.task.id.clone()).collect::<Vec<_>>()
    };
    assert_eq!(ids(&changes.created), [new]);
    assert_eq!(ids(&changes.completed), [done]);
    assert_eq!(titles(&changes.updated), ["Was edited"]);
    assert!(matches!(&changes.deleted[..], [Deleted::Task(t)] if t.task.id == gone));
    assert!(changes.cursor > since);
    let again = atlas.changes(changes.cursor).unwrap();
    assert!(again.created.is_empty() && again.updated.is_empty());
}

#[test]
fn deletes_to_the_trash_and_refuses_unknown_ids() {
    let server = FakeServer::new();
    let mut atlas = connect(&server);
    let task = atlas
        .create_task(CreateTask {
            title: "Bye".into(),
            ..Default::default()
        })
        .unwrap();
    atlas.delete_task(&task.task.id).unwrap();
    assert!(atlas.task(&task.task.id).unwrap().task.deleted_at.is_some());
    assert!(atlas.tasks(&TaskQuery::default()).unwrap().is_empty());
    let err = atlas
        .complete_task("00000000-0000-4000-8000-000000000999")
        .unwrap_err();
    assert_eq!(
        err.to_string(),
        "no task \"00000000-0000-4000-8000-000000000999\""
    );
    let err = atlas
        .create_task(CreateTask {
            title: "  ".into(),
            ..Default::default()
        })
        .unwrap_err();
    assert_eq!(err.to_string(), "a task needs a title");
    let err = atlas
        .create_task(CreateTask {
            title: "x".into(),
            priority: Some(json!(7)),
            ..Default::default()
        })
        .unwrap_err();
    assert_eq!(err.to_string(), "priority must be 1 (highest) to 4 (none)");
    let err = atlas
        .create_task(CreateTask {
            title: "x".into(),
            labels: vec!["nope".into()],
            ..Default::default()
        })
        .unwrap_err();
    assert_eq!(err.to_string(), "no label \"nope\"");
}

#[test]
fn empty_project_string_clears_project_id_to_null() {
    let server = FakeServer::new();
    let mut app = connect(&server);
    let home = app_project(&mut app, "Home");
    app.session_mut().push().unwrap();

    let mut atlas = connect(&server);
    let task = atlas
        .create_task(CreateTask {
            title: "Move to inbox".into(),
            project_id: Some(home),
            ..Default::default()
        })
        .unwrap();
    assert_eq!(task.project_name.as_deref(), Some("Home"));

    let updated = atlas
        .update_task(&task.task.id, vec![("project_id".into(), json!(""))])
        .unwrap();
    assert_eq!(updated.task.project_id, None);
    assert_eq!(updated.project_name, None);
}

#[test]
fn resolves_own_project_from_project_member_without_owner_id() {
    use atlas_core::{Hlc, Operation};
    use uuid::Uuid;

    let server = FakeServer::new();
    let mut app = connect(&server);
    let store = &mut app.session_mut().store;

    // Flutter never writes `owner_id` on project entities: ownership comes from `project_member`
    // (or absence of member rows for unshared projects).
    let own_id = store.new_entity_id();
    for (field, value) in [("name", json!("Work")), ("kind", json!("project"))] {
        store.set(EntityKind::Project, &own_id, field, value);
    }

    let shared_id = store.new_entity_id();
    for (field, value) in [("name", json!("work")), ("kind", json!("project"))] {
        store.set(EntityKind::Project, &shared_id, field, value);
    }
    app.session_mut().push().unwrap();

    // `project_member` rows are server-authored: write them directly into the fake server log.
    {
        let mut st = server.state.lock().unwrap();
        let server_node = Uuid::nil();
        let mut counter = 0u32;
        for (user_id, role) in [
            ("01920000-0000-7000-8000-0000000000bb", "owner"),
            (USER_ID, "editor"),
        ] {
            let member_id = Uuid::new_v4();
            for (field, value) in [
                ("project_id", json!(shared_id)),
                ("user_id", json!(user_id)),
                ("role", json!(role)),
                ("state", json!("active")),
            ] {
                counter += 1;
                let op = Operation::set(
                    EntityKind::ProjectMember,
                    member_id,
                    field,
                    value,
                    Hlc {
                        wall_ms: 1_700_000_000_000,
                        counter,
                        node: server_node,
                    },
                );
                st.seq += 1;
                let seq = st.seq;
                st.ops.push((seq, serde_json::to_value(&op).unwrap()));
            }
        }
    }

    let mut atlas = connect(&server);
    let created = atlas
        .create_task(CreateTask {
            title: "Own work".into(),
            project: Some("Work".into()),
            ..Default::default()
        })
        .unwrap();
    assert_eq!(created.task.project_id.as_deref(), Some(own_id.as_str()));

    let quick = atlas.quick_add("Quick work #Work").unwrap();
    assert_eq!(quick.task.project_id.as_deref(), Some(own_id.as_str()));
}

#[test]
fn disallows_filing_tasks_into_folders() {
    let server = FakeServer::new();
    let mut app = connect(&server);
    let store = &mut app.session_mut().store;

    let folder_id = store.new_entity_id();
    for (field, value) in [("name", json!("Areas")), ("kind", json!("folder"))] {
        store.set(EntityKind::Project, &folder_id, field, value);
    }
    // A folder and a project with the same name: task resolution must pick the project.
    let dup_folder = store.new_entity_id();
    for (field, value) in [("name", json!("Work")), ("kind", json!("folder"))] {
        store.set(EntityKind::Project, &dup_folder, field, value);
    }
    let real_project = store.new_entity_id();
    for (field, value) in [("name", json!("Work")), ("kind", json!("project"))] {
        store.set(EntityKind::Project, &real_project, field, value);
    }
    app.session_mut().push().unwrap();

    let mut atlas = connect(&server);
    // `projects()` still lists folders (used by `projects list`).
    assert!(atlas.projects().iter().any(|p| p.id == folder_id));

    for input in [
        CreateTask {
            title: "In folder by name".into(),
            project: Some("Areas".into()),
            ..Default::default()
        },
        CreateTask {
            title: "In folder by id".into(),
            project_id: Some(folder_id.clone()),
            ..Default::default()
        },
    ] {
        let err = atlas.create_task(input).unwrap_err();
        assert!(
            matches!(err, atlas_client::Error::Atlas { ref code, .. } if code == "unknown_project"),
            "expected unknown_project, got {err:?}"
        );
    }

    let task = atlas
        .create_task(CreateTask {
            title: "In real work".into(),
            project: Some("Work".into()),
            ..Default::default()
        })
        .unwrap();
    assert_eq!(task.task.project_id.as_deref(), Some(real_project.as_str()));

    let err = atlas
        .update_task(&task.task.id, vec![("project_id".into(), json!(folder_id))])
        .unwrap_err();
    assert!(
        matches!(err, atlas_client::Error::Atlas { ref code, .. } if code == "unknown_project")
    );

    let quick = atlas.quick_add("Note #Areas").unwrap();
    assert_eq!(quick.task.project_id, None);
}

#[test]
fn changes_handles_writes_landing_after_initial_sync() {
    use atlas_client::api::{HttpResponse, Transport};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::{Arc, Mutex};

    struct RacingTransport {
        inner: Box<dyn Transport>,
        pull_since: Arc<Mutex<Option<String>>>,
        hits: AtomicUsize,
        on_second_pull: Mutex<Option<Box<dyn FnOnce() + Send>>>,
    }

    impl Transport for RacingTransport {
        fn send(
            &self,
            method: &str,
            url: &str,
            headers: &[(&str, String)],
            body: Option<Vec<u8>>,
        ) -> std::result::Result<HttpResponse, String> {
            let matches_pull = self
                .pull_since
                .lock()
                .unwrap()
                .as_deref()
                .is_some_and(|p| url.contains(p));
            if method == "GET" && matches_pull {
                let n = self.hits.fetch_add(1, Ordering::SeqCst);
                if n == 1 {
                    if let Some(cb) = self.on_second_pull.lock().unwrap().take() {
                        cb();
                    }
                }
            }
            self.inner.send(method, url, headers, body)
        }
    }

    let server = FakeServer::new();
    let mut app = connect(&server);
    app_task(
        &mut app,
        CreateTaskInput {
            title: "Initial".into(),
            ..Default::default()
        },
    );
    app.session_mut().push().unwrap();

    let server_for_cb = server.clone();
    let pull_since: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
    let raced_id: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
    let raced_id_cb = Arc::clone(&raced_id);
    // Inside `changes(since)`, `sync_now()` pulls from `since` (hit 0) and the pull loop queries
    // `since` again (hit 1) right when another device pushes "Raced task".
    let transport = RacingTransport {
        inner: server.transport(),
        pull_since: Arc::clone(&pull_since),
        hits: AtomicUsize::new(0),
        on_second_pull: Mutex::new(Some(Box::new(move || {
            let mut writer = connect(&server_for_cb);
            let id = app_task(
                &mut writer,
                CreateTaskInput {
                    title: "Raced task".into(),
                    ..Default::default()
                },
            );
            writer.session_mut().push().unwrap();
            *raced_id_cb.lock().unwrap() = Some(id);
        }))),
    };
    let mut opts = ConnectOptions::new("http://atlas.test/", &server.token_string());
    opts.transport = Some(Box::new(transport));
    opts.time_zone = Some(TZ.into());
    let mut atlas = TodoClient::connect(opts).unwrap();
    let since = atlas.cursor();
    *pull_since.lock().unwrap() = Some(format!("/sync/pull?since={since}"));

    app_task(
        &mut app,
        CreateTaskInput {
            title: "Before pull".into(),
            ..Default::default()
        },
    );
    app.session_mut().push().unwrap();

    let changes = atlas.changes(since).unwrap();
    let raced_id = raced_id.lock().unwrap().clone().expect("race callback ran");
    assert!(
        changes.deleted.is_empty(),
        "raced task must not be emitted as Deleted::Purged: {:?}",
        changes.deleted
    );
    let created_titles: Vec<&str> = changes
        .created
        .iter()
        .map(|t| t.task.title.as_str())
        .collect();
    assert!(created_titles.contains(&"Before pull"));
    assert!(created_titles.contains(&"Raced task"));
    assert!(changes.created.iter().any(|t| t.task.id == raced_id));

    let next = atlas.changes(changes.cursor).unwrap();
    assert!(next.created.is_empty() && next.updated.is_empty() && next.deleted.is_empty());
}

#[test]
fn read_only_token_refuses_mutations_without_dirtying_store() {
    let server = FakeServer::new();
    let mut writer = connect(&server);
    let existing = writer
        .create_task(CreateTask {
            title: "Existing".into(),
            ..Default::default()
        })
        .unwrap();

    server.state.lock().unwrap().write = false;
    let mut ro = connect(&server);
    let since = ro.cursor();

    let assert_ro = |err: atlas_client::Error, ro: &TodoClient| {
        assert!(
            matches!(err, atlas_client::Error::Atlas { ref code, .. } if code == "api_token_read_only"),
            "expected api_token_read_only, got {err:?}"
        );
        assert!(
            ro.session().store.unsynced_ops().is_empty(),
            "read-only refusal must not leave unsynced ops in the store"
        );
    };

    assert_ro(
        ro.create_task(CreateTask {
            title: "New".into(),
            ..Default::default()
        })
        .unwrap_err(),
        &ro,
    );
    assert_ro(ro.quick_add("Quick task").unwrap_err(), &ro);
    assert_ro(
        ro.update_task(&existing.task.id, vec![("title".into(), json!("Edited"))])
            .unwrap_err(),
        &ro,
    );
    assert_ro(ro.complete_task(&existing.task.id).unwrap_err(), &ro);
    assert_ro(ro.reopen_task(&existing.task.id).unwrap_err(), &ro);
    assert_ro(ro.delete_task(&existing.task.id).unwrap_err(), &ro);

    // Read operations still work on a read-only token.
    assert_eq!(ro.tasks(&TaskQuery::default()).unwrap().len(), 1);
    assert!(ro.changes(since).unwrap().created.is_empty());
}
