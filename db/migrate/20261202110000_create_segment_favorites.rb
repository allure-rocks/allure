class CreateSegmentFavorites < ActiveRecord::Migration[8.1]
  def change
    create_table :segment_favorites do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :segment, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
    end

    add_index :segment_favorites, %i[user_id segment_id], unique: true
  end
end
