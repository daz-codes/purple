# Phase 2 (P2): what a genuine page is for ("Submit my claim for £86.40"), for the debrief, when its
# button can't say so itself ("Sign in"). A portal's button already does.
#
# Nullable, and not enforced by a constraint: links imported before this have none until the next
# import, which requires it. safety_assured isn't needed: adding a nullable column takes no long lock.
class AddTaskToLinks < ActiveRecord::Migration[8.2]
  def change
    add_column :links, :task, :string
    add_check_constraint :links, "task IS NULL OR (outcome = 'portal' AND landing_template <> 'portal')",
      name: "links_task_only_where_needed", validate: false
  end
end
