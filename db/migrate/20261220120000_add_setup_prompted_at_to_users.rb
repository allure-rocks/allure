# frozen_string_literal: true

class AddSetupPromptedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :setup_prompted_at, :datetime
  end
end
