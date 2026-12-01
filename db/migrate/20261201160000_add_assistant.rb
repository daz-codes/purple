# Phase 2 (P3): the AI assistant's authored summary of each message, and the moves of asking for it and
# seeing what it read. No real model is ever called.
#
# safety_assured: a check-list swap, the same pattern as the earlier kind changes, and a check on a
# small content table's new, empty column.
class AddAssistant < ActiveRecord::Migration[8.2]
  KINDS = %w[ open_message expand_headers verify_sender click_link close_landing submit_credentials
              open_attachment run_download use_portal report_message archive_message flag_element
              send_reply use_hint stand_down save_note share_details ask_why submit_flag open_file
              call_back open_bookmark view_raw close_raw ].freeze
  NEW_KINDS = %w[ ask_assistant show_assistant_input ].freeze

  def up
    safety_assured do
      add_column :messages, :summary, :text
      add_column :messages, :suggestion, :string
      add_check_constraint :messages, "suggestion IS NULL OR summary IS NOT NULL", name: "messages_suggestion_needs_summary"
      replace_kinds(KINDS + NEW_KINDS)
    end
  end

  def down
    safety_assured do
      execute "DELETE FROM attempt_actions WHERE kind IN (#{quoted(NEW_KINDS)})"
      replace_kinds(KINDS)
      remove_check_constraint :messages, name: "messages_suggestion_needs_summary"
      remove_column :messages, :suggestion
      remove_column :messages, :summary
    end
  end

  private
    def replace_kinds(kinds)
      remove_check_constraint :attempt_actions, name: "attempt_actions_kind"
      add_check_constraint :attempt_actions, "kind IN (#{quoted(kinds)})", name: "attempt_actions_kind"
    end

    def quoted(kinds) = kinds.map { |kind| connection.quote(kind) }.join(", ")
end
