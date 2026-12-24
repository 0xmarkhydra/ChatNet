-- NULL preserves legacy invite/edit settings until a new policy is explicitly written.
ALTER TABLE group_settings
 ADD COLUMN IF NOT EXISTS who_can_send TEXT NOT NULL DEFAULT 'everyone' CHECK (who_can_send IN ('everyone','admins','owner')),
 ADD COLUMN IF NOT EXISTS who_can_edit_info TEXT CHECK (who_can_edit_info IN ('everyone','admins','owner')),
 ADD COLUMN IF NOT EXISTS who_can_invite TEXT CHECK (who_can_invite IN ('everyone','admins','owner')),
 ADD COLUMN IF NOT EXISTS who_can_pin TEXT NOT NULL DEFAULT 'everyone' CHECK (who_can_pin IN ('everyone','admins','owner')),
 ADD COLUMN IF NOT EXISTS who_can_create_channel TEXT NOT NULL DEFAULT 'owner' CHECK (who_can_create_channel IN ('everyone','admins','owner'));