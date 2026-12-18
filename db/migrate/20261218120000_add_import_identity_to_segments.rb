# frozen_string_literal: true

class AddImportIdentityToSegments < ActiveRecord::Migration[8.1]
  def change
    add_column :segments, :import_key, :string, limit: 255
    add_column :segments, :import_digest, :string, limit: 64

    add_index :segments, %i[user_id import_key], unique: true,
              where: "import_key IS NOT NULL", name: "index_segments_on_member_import_key"
    add_check_constraint :segments,
                         "import_key IS NULL OR char_length(import_key) BETWEEN 1 AND 255",
                         name: "segments_import_key_length"
    add_check_constraint :segments,
                         "import_digest IS NULL OR import_digest ~ '^[0-9a-f]{64}$'",
                         name: "segments_import_digest_format"
    add_check_constraint :segments,
                         "(import_key IS NULL) = (import_digest IS NULL)",
                         name: "segments_import_identity_pair"
  end
end
