# Internal authoring rules, run within MissionImport's transaction and shared import context.
class Content::MissionImport
  module Bookmarks
    BOOKMARK_KEYS = %i[ name url settles waiting ].freeze
    WAITING_KEYS = %i[ message text ].freeze

    private
      # bookmarks: the real sites the player can go to themselves, to check a message:
      #   { name: "HR portal", url: "https://hr.larkhill.example/", settles: [hr_policy, fake_survey],
      #     waiting: [{ message: hr_policy, text: "Hybrid working policy, to sign" }] }
      # settles lists the messages the site can settle, genuine or not. Each thing waiting is about one
      # of the genuine ones. Both stay on the server, and each bookmark gets a neutral id (b1, b2…).
      def import_bookmarks
        bookmarks = @node.each_item(:bookmarks, required: false) do |node, index|
          node.allow_only!(*BOOKMARK_KEYS)
          settles = node.optional(:settles, Array, default: []).map(&:to_s)
          settles.each { |key| bookmarked_message(node, :settles, key) }
          node.check_unique!("settles", settles)

          { "id" => "b#{index + 1}", "name" => fictional(node, :name, node.required(:name)), "url" => bookmark_url(node),
            "settles" => settles, "waiting" => waiting_items(node, settles) }
        end
        @node.saving { @mission.update!(bookmarks:) }
      end

      def bookmark_url(node)
        url = fictional(node, :url, node.required(:url))
        node.error!("url must be a full https:// address") unless url.match?(%r{\Ahttps://[^\s/]+(/\S*)?\z})

        host = URI(url).host
        if @messages.any? { |message| message.links.any? { |link| link.trap? && URI(link.actual_url).host == host } }
          node.error!("#{host} is where a trap goes, so it can't be a bookmark: bookmarks are always the real site")
        end
        url
      end

      def waiting_items(node, settles)
        node.each_item(:waiting, required: false) do |item, _|
          item.allow_only!(*WAITING_KEYS)
          key = item.required(:message)
          message = bookmarked_message(item, :message, key)
          item.error!("#{key} is a phish: only what a genuine message is about can be waiting") if message.phish?
          item.error!("#{key} must be one of the messages this bookmark settles") unless key.in?(settles)

          { "message" => key, "text" => fictional(item, :text, item.required(:text)) }
        end
      end

      def bookmarked_message(node, field, key)
        @messages.find { |message| message.key == key } or
          node.error!("#{field}: \"#{key}\" isn't a message in this mission")
      end
  end
end
