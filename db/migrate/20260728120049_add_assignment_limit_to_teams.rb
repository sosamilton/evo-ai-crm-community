class AddAssignmentLimitToTeams < ActiveRecord::Migration[7.0]
  def change
    add_column :teams, :max_assignment_limit, :integer
    add_column :teams, :limit_enabled, :boolean, default: false, null: false
  end
end
