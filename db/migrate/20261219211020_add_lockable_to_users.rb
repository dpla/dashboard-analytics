# Devise :lockable columns on users, the Dashboard's own accounts table. The
# Hub Portal shares this database; this migration touches no other table.
class AddLockableToUsers < ActiveRecord::Migration[7.2]
  def change
    add_column :users, :failed_attempts, :integer, default: 0, null: false
    add_column :users, :unlock_token, :string
    add_column :users, :locked_at, :datetime
    add_index :users, :unlock_token, unique: true
  end
end
