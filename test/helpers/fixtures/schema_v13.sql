-- v13 发布版本的完整建表语句。
CREATE TABLE IF NOT EXISTS conversations (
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
  auto_retry_enabled INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS messages (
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
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS conversation_branch_selections (
  conversation_id TEXT NOT NULL,
  parent_id TEXT NOT NULL,
  child_id TEXT NOT NULL,
  PRIMARY KEY (conversation_id, parent_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_conversations_updated_at
ON conversations(updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_messages_conversation_node_index
ON messages(conversation_id, node_index);

CREATE INDEX IF NOT EXISTS idx_messages_conversation_parent
ON messages(conversation_id, parent_id);

CREATE TABLE IF NOT EXISTS preset_prompts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  messages_json TEXT NOT NULL DEFAULT '[]',
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS fixed_prompt_sequences (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  steps_json TEXT NOT NULL DEFAULT '[]',
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS collections (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS favorites (
  id TEXT PRIMARY KEY,
  collection_id TEXT,
  user_message_content TEXT NOT NULL,
  assistant_content TEXT NOT NULL,
  assistant_reasoning_content TEXT NOT NULL DEFAULT '',
  source_conversation_id TEXT,
  source_conversation_title TEXT,
  source_assistant_message_id TEXT,
  created_at TEXT NOT NULL,
  assistant_model_display_name TEXT NOT NULL DEFAULT '匿名模型',
  title TEXT,
  FOREIGN KEY (collection_id) REFERENCES collections(id) ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS idx_favorites_created_at
ON favorites(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_favorites_collection_id
ON favorites(collection_id);

CREATE TABLE IF NOT EXISTS template_prompts (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  content TEXT NOT NULL,
  variables_json TEXT NOT NULL DEFAULT '[]',
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS memory_prompts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  content TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS conversation_checkpoints (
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

CREATE INDEX IF NOT EXISTS idx_conversation_checkpoints_conversation_created_at
ON conversation_checkpoints(conversation_id, created_at DESC);

PRAGMA user_version = 13;
