#![cfg_attr(
    not(test),
    deny(clippy::unwrap_used, clippy::expect_used, clippy::panic)
)]

pub mod relaxed_yaml;
pub mod schema;
pub mod yaml_lines;
pub mod yaml_parser;
pub mod yaml_writer;

pub use relaxed_yaml::{relax_yaml, EditorSchemaSpec, SchemaKind, SchemaNode};
pub use schema::CLASH_SCHEMA_JSON;
pub use yaml_lines::{parse_yaml_line, relax_yaml_scalar, unquote_yaml, ParsedYamlLine};
pub use yaml_parser::{parse_profile_config_to_json, parse_yaml_scalar, parse_yaml_to_json};
pub use yaml_writer::{sanitize_profile_config, write_yaml};
