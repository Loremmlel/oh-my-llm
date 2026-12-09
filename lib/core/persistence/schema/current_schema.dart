import 'package:oh_my_llm/core/constants/app_reserved_entities.dart';
import 'package:sqlite3/sqlite3.dart';

void createCurrentSchema(Database db) {
  db.execute('''
    CREATE TABLE conversations (
      id TEXT PRIMARY KEY,
      title TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      selected_model_id TEXT,
      selected_preset_prompt_id TEXT,
      reasoning_enabled INTEGER NOT NULL DEFAULT 0,
      reasoning_effort TEXT NOT NULL,
      selected_checkpoint_id TEXT,
      excluded_message_ids_json TEXT NOT NULL DEFAULT '[]',
      auto_retry_enabled INTEGER NOT NULL DEFAULT 0,
      selected_world_book_ids_json TEXT NOT NULL DEFAULT '[]',
      trailing_directive_enabled INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE messages (
      id TEXT PRIMARY KEY,
      conversation_id TEXT NOT NULL,
      node_index INTEGER NOT NULL,
      parent_id TEXT,
      role TEXT NOT NULL,
      content TEXT NOT NULL,
      reasoning_content TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      assistant_model_display_name TEXT NOT NULL DEFAULT '匿名模型',
      user_message_segments_json TEXT NOT NULL DEFAULT '[]',
      applied_checkpoint_title TEXT NOT NULL DEFAULT '',
      template_prompt_id TEXT DEFAULT NULL,
      template_variable_values_json TEXT NOT NULL DEFAULT '{}',
      finish_reason TEXT DEFAULT NULL,
      token_usage_json TEXT,
      images_json TEXT NOT NULL DEFAULT '[]',
      FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
    );

    CREATE TABLE conversation_branch_selections (
      conversation_id TEXT NOT NULL,
      parent_id TEXT NOT NULL,
      child_id TEXT NOT NULL,
      PRIMARY KEY (conversation_id, parent_id),
      FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
    );

    CREATE INDEX idx_conversations_updated_at
    ON conversations(updated_at DESC);

    CREATE INDEX idx_messages_conversation_node_index
    ON messages(conversation_id, node_index);

    CREATE INDEX idx_messages_conversation_parent
    ON messages(conversation_id, parent_id);

    CREATE TABLE preset_prompts (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      messages_json TEXT NOT NULL DEFAULT '[]',
      updated_at TEXT NOT NULL,
      single_system_prompt INTEGER NOT NULL DEFAULT 0,
      syntax TEXT NOT NULL DEFAULT 'plain',
      custom_reasoning_tag TEXT NOT NULL DEFAULT '',
      random_header INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE fixed_prompt_sequences (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      steps_json TEXT NOT NULL DEFAULT '[]',
      updated_at TEXT NOT NULL
    );

    CREATE TABLE collections (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      created_at TEXT NOT NULL
    );

    CREATE TABLE favorites (
      id TEXT PRIMARY KEY,
      collection_id TEXT NOT NULL,
      user_message_content TEXT NOT NULL,
      assistant_content TEXT NOT NULL,
      assistant_reasoning_content TEXT NOT NULL DEFAULT '',
      source_conversation_id TEXT,
      source_conversation_title TEXT,
      source_assistant_message_id TEXT,
      created_at TEXT NOT NULL,
      assistant_model_display_name TEXT NOT NULL DEFAULT '匿名模型',
      title TEXT,
      collection_assigned_at TEXT NOT NULL,
      FOREIGN KEY (collection_id) REFERENCES collections(id) ON DELETE RESTRICT
    );

    CREATE INDEX idx_favorites_created_at
    ON favorites(created_at DESC);

    CREATE INDEX idx_favorites_collection_created
    ON favorites(collection_id, created_at DESC, id DESC);

    CREATE INDEX idx_favorites_collection_assigned
    ON favorites(collection_id, collection_assigned_at DESC);

    CREATE TABLE template_prompts (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      content TEXT NOT NULL,
      variables_json TEXT NOT NULL DEFAULT '[]',
      updated_at TEXT NOT NULL
    );

    CREATE TABLE memory_prompts (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      content TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );

    CREATE TABLE conversation_checkpoints (
      id TEXT PRIMARY KEY,
      conversation_id TEXT NOT NULL,
      title TEXT NOT NULL,
      content TEXT NOT NULL,
      parent_checkpoint_id TEXT,
      covered_until_message_id TEXT,
      source_memory_prompt_name TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
    );

    CREATE INDEX idx_conversation_checkpoints_conversation_created_at
    ON conversation_checkpoints(conversation_id, created_at DESC);

    CREATE TABLE world_books (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      entries_json TEXT NOT NULL DEFAULT '[]',
      updated_at TEXT NOT NULL
    );

    CREATE TABLE agent_workspaces (
      id TEXT PRIMARY KEY, updated_at TEXT NOT NULL, record_json TEXT NOT NULL,
      draft TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE agent_runs (
      id TEXT PRIMARY KEY, workspace_id TEXT NOT NULL, started_at TEXT NOT NULL,
      status TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY (workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE INDEX idx_agent_runs_workspace ON agent_runs(workspace_id, started_at DESC, id DESC);

    CREATE TABLE agent_documents (
      workspace_id TEXT NOT NULL, name TEXT NOT NULL, content TEXT NOT NULL,
      document_id TEXT NOT NULL, kind TEXT NOT NULL, source_run_id TEXT,
      PRIMARY KEY(workspace_id, name),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE TABLE agent_document_undo (
      workspace_id TEXT NOT NULL, run_id TEXT NOT NULL, name TEXT NOT NULL,
      before_json TEXT, before_source_run_id TEXT,
      PRIMARY KEY(workspace_id, run_id, name),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );

    CREATE TABLE agent_configurations (
      workspace_id TEXT NOT NULL, name TEXT NOT NULL, record_json TEXT NOT NULL,
      PRIMARY KEY(workspace_id, name),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );

    CREATE TABLE agent_story_states (
      workspace_id TEXT PRIMARY KEY, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );

    CREATE TABLE agent_story_rounds (
      sequence INTEGER PRIMARY KEY AUTOINCREMENT,
      id TEXT NOT NULL UNIQUE, workspace_id TEXT NOT NULL,
      status TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE INDEX idx_agent_story_rounds_workspace ON agent_story_rounds(workspace_id, sequence DESC);
    CREATE TABLE agent_context_batches (
      workspace_id TEXT PRIMARY KEY, id TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );

    CREATE TABLE agent_history_items (
      workspace_id TEXT NOT NULL, id TEXT NOT NULL, item_json TEXT NOT NULL,
      PRIMARY KEY(workspace_id, id),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE TABLE agent_history_entries (
      workspace_id TEXT NOT NULL, id TEXT NOT NULL,
      parent_id TEXT NOT NULL, item_id TEXT NOT NULL,
      PRIMARY KEY(workspace_id, id),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE,
      FOREIGN KEY(workspace_id, item_id) REFERENCES agent_history_items(workspace_id, id)
    );

    CREATE INDEX idx_agent_runs_parent ON agent_runs(
      workspace_id, json_extract(record_json, '\$.parentId'), started_at, id
    );
  ''');
  db.execute(
    'INSERT INTO collections (id, name, created_at) VALUES (?, ?, ?);',
    [
      AppReservedEntities.uncategorizedFavoriteCollectionId,
      AppReservedEntities.uncategorizedFavoriteCollectionName,
      DateTime.now().toIso8601String(),
    ],
  );
}
