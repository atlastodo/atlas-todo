//! The task rules of `@atlastodo/todo-core` (`packages/todo-core`, and its SDK's `parseDue`), checked
//! against the fixtures in `test-vectors/`, recorded from the TypeScript rules before 0.2.

pub mod dates;
pub mod filter;
pub mod quick_add;
pub mod recurrence;
pub mod task;

#[cfg(test)]
mod vectors;
