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
      # of the genuine ones. Both stay on the server. Each bookmark gets a neutral id made from its URL,
      # which the player sees anyway. The action log refers to bookmarks by id, and content is
      # re-imported on every boot, so an id must never move to another site when the list changes.
      def import_bookmarks
        bookmarks = @node.each_item(:bookmarks, required: false) do |node, _|
          node.allow_only!(*BOOKMARK_KEYS)
          settles = node.optional(:settles, Array, default: []).map(&:to_s)
          settles.each { |key| bookmarked_message(node, :settles, key) }
          node.check_unique!("settles", settles)

          url = bookmark_url(node)
          { "id" => bookmark_id(url), "name" => fictional(node, :name, node.required(:name)), "url" => url,
            "settles" => settles, "waiting" => waiting_items(node, settles) }
        end
        @node.check_unique!("bookmark url", bookmarks.map { |bookmark| bookmark["url"] })
        @node.saving { @mission.update!(bookmarks:) }
      end

      def bookmark_id(url)
        "b#{Digest::SHA256.hexdigest(url).first(12)}"
      end

      def bookmark_url(node)
        url = fictional(node, :url, node.required(:url))
        node.error!("url must be a full https:// address") unless url.match?(%r{\Ahttps://[^\s/]+(/\S*)?\z})

        node.error!("url can't be in Punycode (xn--)") if url.match?(/xn--/i)
        host = comparable_host(url)
        node.error!("url must be a full https:// address") if host.empty?
        if @messages.any? { |message| message.links.any? { |link| link.trap? && comparable_host(link.actual_url) == host } }
          node.error!("#{host} is where a trap goes, so it can't be a bookmark: bookmarks are always the real site")
        end
        url
      rescue URI::InvalidURIError
        node.error!("url isn't a valid address (#{url})")
      end

      # Case and a trailing dot make no difference to where a hostname goes, but URI keeps both.
      def comparable_host(url)
        URI(url).host.to_s.downcase.delete_suffix(".")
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
