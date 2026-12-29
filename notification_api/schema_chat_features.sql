-- Jalankan sekali setelah schema_chat.sql
USE kampus_notif;
ALTER TABLE conversation_members ADD typing_until DATETIME(6);
ALTER TABLE messages
    ADD reply_id INT,
    ADD edited BOOLEAN NOT NULL DEFAULT FALSE,
    ADD deleted BOOLEAN NOT NULL DEFAULT FALSE,
    ADD reactions JSON,
    ADD filename VARCHAR(180),
    ADD attachment MEDIUMBLOB,
    ADD changed_at DATETIME(6) DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    ADD INDEX idx_chat_changes (conversation_id, changed_at);
