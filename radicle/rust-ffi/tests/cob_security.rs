//! Issue state someone other than its author or a delegate tried to forge.
//!
//! Anyone can put a change on an issue under their own namespace, and a seed
//! will replicate it. What keeps it from counting is the `radicle` crate's
//! evaluation, which `cobs.rs` relies on completely. Both attacks below closed
//! the issue under `radicle` 0.25.1 and were fixed in Radicle 1.11 (0.26).

mod fixture;

use fixture::{init_profile, init_repo, parse, Fixture};

use radicle::cob::change::{Storage as _, Template};
use radicle::cob::issue::{Action, CloseReason, Issues, State, TYPENAME};
use radicle::cob::store::{access::WriteAs, encoding};
use radicle::cob::{Contents, ObjectId};
use radicle::crypto::{Seed, Signer as _, SigningKey};
use radicle::git::raw;
use radicle::git::Oid;
use radicle::storage::git::Repository;
use radicle::storage::{ReadRepository as _, ReadStorage as _, WriteRepository as _};

const CLOSED: State = State::Closed {
    reason: CloseReason::Other,
};

fn mallory() -> SigningKey {
    SigningKey::from_seed(Seed::new([66u8; 32]))
}

fn open_storage(f: &Fixture, rid: &str) -> Repository {
    let id = radicle::identity::RepoId::from_urn(rid).expect("valid rid");
    f.profile.storage.repository(id).expect("repo in storage")
}

fn status(f: &Fixture, rid: &str, id: &ObjectId) -> String {
    let v = parse(&radicle_local_ffi::cobs::get_issue(
        &f.home(),
        rid,
        &id.to_string(),
    ));
    v["state"]["status"]
        .as_str()
        .unwrap_or_else(|| panic!("no status in {v}"))
        .to_string()
}

/// Point Mallory's own ref for the issue at `entry`, as a fetch from her would.
fn publish_as_mallory(repo: &Repository, id: &ObjectId, entry: Oid) {
    let name = format!(
        "refs/namespaces/{}/refs/cobs/{}/{id}",
        mallory().public_key(),
        *TYPENAME
    );
    repo.raw()
        .reference(&name, entry.into(), true, "mallory")
        .expect("could not write Mallory's ref");
}

/// The signature over the commit's tree: the last `gpgsig` header. Radicle 1.11
/// puts its commit signature in front of it.
fn tree_signature(commit: &raw::Commit) -> String {
    let header = commit.raw_header().expect("commit header");
    let (_, last) = header.rsplit_once("\ngpgsig ").expect("a signed commit");
    let mut lines = last.lines();
    let first = lines.next().expect("signature text");
    std::iter::once(first)
        .chain(lines.map_while(|line| line.strip_prefix(' ')))
        .collect::<Vec<_>>()
        .join("\n")
}

/// Copy `entry` onto `parent`, keeping the author's tree and tree signature.
/// This needs nothing but the public repository.
fn replay(repo: &Repository, entry: Oid, parent: Oid) -> Oid {
    let raw = repo.raw();
    let original = raw.find_commit(entry.into()).expect("entry");
    let identity = repo.identity_head().expect("identity head");
    let parents = [parent, identity].map(|oid| raw.find_commit(oid.into()).expect("parent"));
    let when = raw::Signature::new(
        "mallory",
        "mallory@localhost",
        &raw::Time::new(1_900_000_000, 0),
    )
    .expect("git signature");

    let buffer = raw
        .commit_create_buffer(
            &when,
            &when,
            original.message().expect("message"),
            &original.tree().expect("tree"),
            &parents.iter().collect::<Vec<_>>(),
        )
        .expect("commit buffer");
    raw.commit_signed(
        std::str::from_utf8(&buffer).expect("utf-8"),
        &tree_signature(&original),
        None,
    )
    .expect("replayed commit")
    .into()
}

/// An identity document that lists Mallory as a delegate and that nobody else
/// has accepted.
fn forged_identity(repo: &Repository) -> Oid {
    let mut doc = repo.identity_doc().expect("identity").doc.edit();
    doc.delegate(mallory().public_key().into());
    let doc = doc.verified().expect("valid document");

    let raw = repo.raw();
    let blob = raw
        .blob(&serde_json::to_vec(&doc).expect("document JSON"))
        .expect("blob");
    let mut embeds = raw.treebuilder(None).expect("tree");
    embeds
        .insert(*radicle::identity::doc::PATH, blob, 0o100644)
        .expect("document entry");
    let mut root = raw.treebuilder(None).expect("tree");
    root.insert("embeds", embeds.write().expect("embeds"), 0o040000)
        .expect("embeds entry");
    let tree = raw.find_tree(root.write().expect("root")).expect("tree");
    let when = raw::Signature::now("mallory", "mallory@localhost").expect("git signature");
    raw.commit(None, &when, &when, "forged", &tree, &[])
        .expect("forged identity commit")
        .into()
}

#[test]
fn a_replayed_close_does_not_close_a_reopened_issue() {
    let f = init_profile("cob-replay");
    let (rid, _) = init_repo(&f, "replay-repo", "replay");
    let repo = open_storage(&f, &rid);
    let signer = f.profile.signer().expect("signer");
    let mut store = Issues::open(&repo, WriteAs::new(&signer)).expect("open issues");
    let mut cache = radicle::cob::cache::NoCache;
    let mut issue = store
        .create(
            "a bug".parse().expect("title"),
            "it breaks",
            &[],
            &[],
            [],
            &mut cache,
        )
        .expect("create issue");
    let id = *issue.id();

    let close = issue.lifecycle(CLOSED).expect("close");
    assert_eq!(status(&f, &rid, &id), "closed", "a real close must count");
    let reopen = issue.lifecycle(State::Open).expect("reopen");
    assert_eq!(status(&f, &rid, &id), "open");

    let replayed = replay(&repo, close, reopen);
    publish_as_mallory(&repo, &id, replayed);

    assert_eq!(status(&f, &rid, &id), "open", "the replayed close counted");
}

#[test]
fn a_forged_identity_does_not_make_a_stranger_a_delegate() {
    let f = init_profile("cob-forged-identity");
    let (rid, _) = init_repo(&f, "forged-repo", "forged");
    let repo = open_storage(&f, &rid);
    let signer = f.profile.signer().expect("signer");
    let mut store = Issues::open(&repo, WriteAs::new(&signer)).expect("open issues");
    let mut cache = radicle::cob::cache::NoCache;
    let id = *store
        .create(
            "a bug".parse().expect("title"),
            "it breaks",
            &[],
            &[],
            [],
            &mut cache,
        )
        .expect("create issue")
        .id();

    let action = encoding::encode(Action::Lifecycle { state: CLOSED }).expect("action");
    let entry = repo
        .store(
            Some(forged_identity(&repo)),
            vec![],
            &mallory(),
            Template {
                version: Default::default(),
                type_name: TYPENAME.clone(),
                tips: vec![*id],
                message: "close".to_string(),
                embeds: vec![],
                contents: Contents::new(action),
            },
        )
        .expect("store Mallory's change");
    publish_as_mallory(&repo, &id, entry.id);

    assert_eq!(status(&f, &rid, &id), "open", "Mallory closed the issue");
}
