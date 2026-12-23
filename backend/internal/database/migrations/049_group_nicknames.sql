ALTER TABLE conversation_members
 ADD COLUMN IF NOT EXISTS nickname TEXT NOT NULL DEFAULT '' CHECK(char_length(nickname)<=64);
