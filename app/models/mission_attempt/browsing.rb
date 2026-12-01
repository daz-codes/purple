# The in-game browser. Clicking a link, or opening an attachment or a bookmark, opens it in a tab; the server
# decides which page appears there. Hovering to see the real URL is free and needs no move.
module MissionAttempt::Browsing
  extend ActiveSupport::Concern

  TAB_OPENERS = %w[ click_link open_attachment open_bookmark ].freeze
  TAB_CLOSERS = %w[ close_landing ].freeze
  # Pressing a page's button. What happens next depends only on what the page looks like, never on
  # whether it was genuine: opening a file closes its prompt (nothing else visible happens), and any
  # other page stays open, showing a plain confirmation.
  TAB_SUBMITTERS = %w[ submit_credentials run_download use_portal open_file ].freeze

  def visit(link)
    acting_on(link.message) { open_tab :click_link, link.message, { "link" => link.key } }
  end

  def open_attachment(message, attachment_id)
    acting_on(message) do
      attachment = message.attachment(attachment_id) or reject "That attachment isn't there."

      open_tab :open_attachment, message, { "attachment" => attachment["id"] }
    end
  end

  def close_tab
    acting_on do
      tab = current_tab or reject "There's no page open."

      record :close_landing, message: tab.message, result: tab.source
    end
  end

  # The open tab, if any: the last link or attachment opened, unless it's been closed since. A tab
  # whose message has been dealt with, or whose link or attachment a content re-import removed, is
  # gone too, so nothing more can be done on it.
  def current_tab
    return @current_tab if defined?(@current_tab)

    index = actions.rindex { |action| action.kind.in?(TAB_OPENERS) || action.kind.in?(TAB_CLOSERS) }
    action = actions[index] if index
    message = arrived_messages.find { |arrived| arrived.key == action.target_key } if action&.kind.in?(TAB_OPENERS)
    if message && !handled?(message)
      submitted = actions.drop(index + 1).any? { |later| later.kind.in?(TAB_SUBMITTERS) }
      tab = MissionAttempt::Tab.new(message:, source: action.result, submitted:)
    end
    @current_tab = (tab if tab&.showable? && !(tab.submitted? && tab.landing == "download"))
  end

  def reload(*)
    remove_instance_variable(:@current_tab) if defined?(@current_tab)
    super
  end

  private
    # A second click on the page already open (a double-click, or a held Enter) changes nothing.
    def open_tab(kind, message, source, penalty: 0)
      reject "That's already open." if MissionAttempt::Tab.new(message:, source:).same_page?(current_tab)

      record kind, message:, penalty:, result: source
    end

    def current_tab_showing!(landings, otherwise)
      tab = current_tab
      reject otherwise unless tab&.landing.in?(landings)
      reject "That's already been sent." if tab.submitted?
      tab
    end

    # Presses the open page's button, sharing any chips picked for its fields first. The page must show
    # one of the given landings, so the move depends on the page's look, never on whether it's genuine.
    # A page that always asks for a detail insists on it, genuine or not, so trying something else
    # first says nothing about the page.
    def press_button(landings, otherwise, details: [])
      acting_on do
        tab = current_tab_showing!(landings, otherwise)
        required = tab.required_detail
        reject "Pick your #{required.label.downcase} first." if required && Array(details).map(&:to_s).exclude?(required.key)
        share_on_page(tab, details)
        record tab.press_kind, message: tab.message, result: tab.source
      end
    end
end
