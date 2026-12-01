# Phase 2 (P2): five more landing templates, and the text authored for a page (the app asking for
# permissions, the steps of a human check…). Like the template, it's only what the page says.
#
# safety_assured: links is a small content table, so the constraint swap holds no long locks.
class AddPagesToLinks < ActiveRecord::Migration[8.2]
  TEMPLATES = %w[ portal sign_in download article document ].freeze
  NEW_TEMPLATES = %w[ viewer popup payment consent human_check ].freeze

  def up
    safety_assured do
      add_column :links, :page, :jsonb, null: false, default: {}
      add_check_constraint :links, "jsonb_typeof(page) = 'object'", name: "links_page_object"
      replace_templates(TEMPLATES + NEW_TEMPLATES)
    end
  end

  # Refused by the old constraint, with nothing changed, while any link uses a new template.
  def down
    safety_assured do
      replace_templates(TEMPLATES)
      remove_check_constraint :links, name: "links_page_object"
      remove_column :links, :page
    end
  end

  private
    def replace_templates(templates)
      remove_check_constraint :links, name: "links_landing_template"
      add_check_constraint :links, "landing_template IN (#{templates.map { |template| connection.quote(template) }.join(", ")})",
        name: "links_landing_template"
    end
end
