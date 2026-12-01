# Phase 2 (P2): a link's landing template says only what its page looks like, and its outcome alone says
# what the page does. So the templates named after an outcome are renamed, "document" (so far only for
# attachments) becomes one a link can open, and the button label belongs to the portal template rather
# than the portal outcome. Finished attempts' copies of their content (MissionAttempt::ContentSnapshot)
# are rewritten too, so old debriefs keep working.
#
# safety_assured: links is a small content table, so the updates and constraint swaps hold no long locks.
class MakeLandingTemplatesNeutral < ActiveRecord::Migration[8.2]
  RENAMES = { "credential_harvest" => "sign_in", "malware_download" => "download", "harmless" => "article" }.freeze

  def up
    safety_assured do
      remove_check_constraint :links, name: "links_portal_action_only_on_portals"
      remove_check_constraint :links, name: "links_landing_template"
      rename_templates(RENAMES)
      add_check_constraint :links, "landing_template IN ('portal', 'sign_in', 'download', 'article', 'document')",
        name: "links_landing_template"
      add_check_constraint :links, "(landing_template = 'portal') = (portal_action IS NOT NULL)",
        name: "links_portal_action_only_on_portals"
      # A page with a button needs an outcome for pressing it, and one without can't have one.
      add_check_constraint :links, "(outcome = 'harmless') = (landing_template IN ('article', 'document'))",
        name: "links_harmless_without_button"
    end
  end

  # Only possible while every link still pairs its template with its outcome the old way: otherwise the
  # old constraints refuse, and nothing is changed.
  def down
    safety_assured do
      remove_check_constraint :links, name: "links_harmless_without_button"
      remove_check_constraint :links, name: "links_portal_action_only_on_portals"
      remove_check_constraint :links, name: "links_landing_template"
      rename_templates(RENAMES.invert)
      add_check_constraint :links, "landing_template IN ('portal', 'harmless', 'credential_harvest', 'malware_download')",
        name: "links_landing_template"
      add_check_constraint :links, "(outcome = 'portal') = (portal_action IS NOT NULL)",
        name: "links_portal_action_only_on_portals"
    end
  end

  private
    def rename_templates(names)
      names.each do |from, to|
        execute "UPDATE links SET landing_template = #{connection.quote(to)} WHERE landing_template = #{connection.quote(from)}"
      end
      rewrite_snapshots(names)
    end

    def rewrite_snapshots(names)
      select_rows("SELECT id, result_content FROM mission_attempts WHERE result_content <> '{}'::jsonb").each do |id, json|
        content = JSON.parse(json)
        links = Array(content["messages"]).flat_map { |message| Array(message["links"]) }
        next if links.none? { |link| names.key?(link["landing_template"]) }

        links.each { |link| link["landing_template"] = names.fetch(link["landing_template"], link["landing_template"]) }
        execute "UPDATE mission_attempts SET result_content = #{connection.quote(content.to_json)}::jsonb WHERE id = #{Integer(id)}"
      end
    end
end
