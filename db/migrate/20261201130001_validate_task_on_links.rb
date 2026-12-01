class ValidateTaskOnLinks < ActiveRecord::Migration[8.2]
  def change
    validate_check_constraint :links, name: "links_task_only_where_needed"
  end
end
