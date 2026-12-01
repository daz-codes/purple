module Content
  # Turns an authored message body into the safe HTML the game renders.
  #
  # 1. Rejects anything outside a small allowlist: no scripts, styles, images, comments, or
  #    attributes other than href on links, and one of the neutral hiding classes (Message::Trick) on a
  #    span. MissionImport only allows those in a phish, each with a red flag. Authors may not set ids or data attributes, so no
  #    element can be given a revealing name like "flag-urgency".
  # 2. Gives every paragraph-like element (p1, p2…) and every link (l1, l2…) a neutral anchor, so
  #    flaggable elements don't stand out from the rest. Anchors are data-anchor attributes, not
  #    DOM ids: they're numbered per message, so ids would clash when two bodies share a page.
  # 3. Replaces each <a> with a <span> carrying its key and URLs. No real href ever reaches the
  #    browser; clicking is handled by the server.
  # 3b. Splits the text of every leaf block into sentences, each wrapped in a span with a neutral
  #    anchor (p1s1, p1s2…), so a player can flag one sentence. Every sentence gets one, so the
  #    markup says nothing about where the red flags are.
  # 3c. Checks that hidden text is a whole sentence of its own, so clicking a sentence the player can see
  #    never finds it.
  # 3d. Marks each invisible character inside a word, so View raw can draw it. The word must be in a
  #    sentence, or it couldn't be found as a trick (Message::Trick) or flagged.
  # 4. Rejects invisible, unusual and non-Latin characters, apart from the tricks in Disguise: one that
  #    splits a word, and lookalike letters in a link's address. A lookalike address is stored in
  #    Punycode, which gives it away. MissionImport only allows either in a phish, with a red flag.
  # 4b. Checks every URL, email address and host name is fictional (see ReservedNames).
  # 5. Runs the result through Rails' safe-list sanitizer as a second line of defence.
  class MessageBody
    ExtractedLink = Data.define(:key, :href, :text)

    class Invalid < StandardError; end

    FORMATTING_TAGS = %w[ p br strong em b i u ul ol li blockquote h3 h4 hr small ].freeze
    ANCHOR_TAGS = %w[ p li blockquote h3 h4 ].freeze
    # Elements that start a new line when rendered, so their text mustn't run into the next one's.
    BLOCK_TAGS = (ANCHOR_TAGS + %w[ br hr ul ol ]).freeze
    OUTPUT_TAGS = (FORMATTING_TAGS + %w[ span ]).freeze
    OUTPUT_ATTRIBUTES = %w[
      class role tabindex data-anchor data-controller data-action data-link-key data-display-url data-actual-url
    ].freeze

    # html: the safe HTML to store and render. element_ids: every neutral anchor (p1…, l1…), for
    # checking red flags. links: the extracted links, matched against the mission's link rules.
    attr_reader :html, :element_ids, :links

    # Raises Invalid, naming the problem, if the authored body breaks any of the rules above.
    def initialize(authored_html)
      authored_html = authored_html.to_s
      raise Invalid, "body is empty" if authored_html.strip.empty?

      fragment = Nokogiri::HTML5.fragment(authored_html)
      check_allowlist!(fragment)
      check_characters!(fragment)
      check_text_is_fictional!(fragment)

      anchors = assign_paragraph_anchors(fragment)
      @links = rewrite_links(fragment)
      mark_invisible_characters(fragment)
      wrap_sentences(fragment)
      check_hidden_text_stands_alone!(fragment)
      check_split_words_are_in_sentences!(fragment)
      @element_ids = anchors + @links.map(&:key)
      @html = sanitize(fragment.to_html)
    end

    private
      def check_allowlist!(fragment)
        fragment.traverse do |node|
          raise Invalid, "comments are not allowed (they can leak answers in the page source)" if node.comment?
          next unless node.element?

          next check_hidden_text!(node) if node.name == "span"

          unless FORMATTING_TAGS.include?(node.name) || node.name == "a"
            raise Invalid, "<#{node.name}> is not allowed. Use only: #{(FORMATTING_TAGS + %w[a]).join(", ")}"
          end

          node.attribute_nodes.each do |attribute|
            next if node.name == "a" && attribute.name == "href"

            raise Invalid, "attribute #{attribute.name}=\"#{attribute.value}\" on <#{node.name}> is not allowed " \
                           "(the importer assigns neutral ids itself; only href on <a> is permitted)"
          end
        end
      end

      # A span is only for hiding text: one hiding class, nothing else, and plain text inside.
      def check_hidden_text!(span)
        unless span.attribute_nodes.map(&:name) == [ "class" ] && span["class"].in?(Message::Trick::STYLES)
          raise Invalid, "a <span> only hides text, so it needs one of these classes and nothing else: #{Message::Trick::STYLES.join(", ")}"
        end
        raise Invalid, "hidden text must be plain text" if span.children.any? { |child| !child.text? }
        raise Invalid, "hidden text can't be empty" if span.text.strip.empty?
      end

      def check_hidden_text_stands_alone!(fragment)
        fragment.css(Message::Trick::STYLES.map { |style| "span.#{style}" }.join(", ")).each do |span|
          sentence = span.parent
          next if sentence["data-anchor"].to_s.match?(Message::Paragraph::SENTENCE_ANCHOR) && sentence.text.strip == span.text.strip

          raise Invalid, "hidden text must be a sentence of its own, not part of one the player can see (\"#{span.text.strip}\")"
        end
      end

      def check_split_words_are_in_sentences!(fragment)
        fragment.css("span.#{Message::Trick::MARKER}").each do |marker|
          next if marker.ancestors("span.sentence").any?

          raise Invalid, "a split word (U+200B) must be in a paragraph, or a list item or quote with no other blocks inside it"
        end
      end

      def check_characters!(fragment)
        fragment.xpath(".//text()").each do |node|
          allow = case node.parent&.name
          when "a" then Disguise::LOOKALIKES.keys
          when "span" then []
          else [ Disguise::ZERO_WIDTH ]
          end
          unexpected = Disguise.unexpected_in(node.text, allow:)
          raise Invalid, "invisible, unusual or non-Latin characters are not allowed: #{unexpected.join(", ")}" if unexpected.any?

          if node.text.match?(/(?<!\p{L})#{Disguise::ZERO_WIDTH}|#{Disguise::ZERO_WIDTH}(?!\p{L})/o)
            raise Invalid, "an invisible character (U+200B) can only split a word, with a letter on each side"
          end
        end
      end

      def mark_invisible_characters(fragment)
        fragment.xpath(".//text()").select { |node| node.text.include?(Disguise::ZERO_WIDTH) }.each do |node|
          node.text.split(/(#{Disguise::ZERO_WIDTH})/o).reject(&:empty?).each do |part|
            replacement = if part == Disguise::ZERO_WIDTH
              fragment.document.create_element("span", part, "class" => Message::Trick::MARKER)
            else
              fragment.document.create_text_node(part)
            end
            node.add_previous_sibling(replacement)
          end
          node.unlink
        end
      end

      LOOKALIKE_HOST = /\A[a-z0-9.\-#{Disguise::LOOKALIKES.keys.join}]+\z/

      # Where a link really goes. Lookalike letters can only be in the host, in a label that also has
      # Latin letters (so it's a disguise, not another language), and the link's text must show that host.
      # It's stored in Punycode, as browsers show it.
      def real_address(key, href, text)
        raise Invalid, "link #{key}: write a lookalike address with its own letters, not in Punycode (xn--)" if href.match?(/xn--/i)

        unless Disguise.lookalikes?(href)
          raise Invalid, "link #{key}'s text has lookalike letters, so its address must have them too" if Disguise.lookalikes?(text)
          return href
        end

        host = href[%r{\Ahttps?://([^/?#:]+)}, 1].to_s
        unless host.match?(LOOKALIKE_HOST) && !Disguise.lookalikes?(href.sub(host, "")) &&
            host.split(".").all? { |label| label.ascii_only? || label.match?(/[a-z]/) }
          raise Invalid, "link #{key}: lookalike letters can only be in its host, mixed with Latin letters in lower case"
        end
        unless text.include?(host) && !Disguise.lookalikes?(text.sub(host, ""))
          raise Invalid, "link #{key} has a lookalike address, so its text must show that address"
        end
        href.sub(host, Punycode.new(host).to_s)
      end

      def check_text_is_fictional!(fragment)
        unreserved = ReservedNames.unreserved_names_in(rendered_text(fragment))
        return if unreserved.empty?

        raise Invalid, "uses names outside the reserved fictional set: #{unreserved.join(", ")}. " \
                       "Use example.com/.net/.org, or the .example, .test or .invalid domains"
      end

      # The text as a reader sees it: block elements are separated, so "<li>Larkhill</li><li>example.com</li>"
      # isn't read as "Larkhillexample.com", while inline elements still join, so "real<b>bank.com</b>"
      # is read as "realbank.com". Link targets are checked separately in rewrite_links.
      def rendered_text(fragment)
        text = +""
        fragment.traverse do |node|
          text << " " if node.element? && BLOCK_TAGS.include?(node.name)
          text << node.text if node.text?
        end
        text
      end

      def assign_paragraph_anchors(fragment)
        fragment.css(ANCHOR_TAGS.join(", ")).each_with_index.map do |node, index|
          node["data-anchor"] = "p#{index + 1}"
        end
      end

      def rewrite_links(fragment)
        fragment.css("a").each_with_index.map do |anchor, index|
          key = "l#{index + 1}"
          href = anchor["href"].to_s.strip
          text = anchor.text.strip

          raise Invalid, "link #{key} (\"#{text}\") has no href" if href.empty?
          raise Invalid, "link #{key} has no text" if text.empty?
          href = real_address(key, href, text)
          unless ReservedNames.reserved_url?(href)
            raise Invalid, "link #{key} points to #{href}, which isn't an http(s) URL on a reserved fictional domain"
          end
          if anchor.element_children.any?
            raise Invalid, "link #{key} must contain plain text only"
          end

          span = fragment.document.create_element("span", text,
            "data-anchor" => key, "class" => "fake-link", "role" => "link", "tabindex" => "0",
            "data-controller" => "fake-link", "data-link-key" => key,
            "data-display-url" => text, "data-actual-url" => href)
          anchor.replace(span)

          ExtractedLink.new(key:, href:, text:)
        end
      end

      # A sentence ends at ., ! or ? followed by whitespace. Elements (links, bold text…) are kept
      # whole inside the sentence they start in. Hidden text also ends its sentence, if a space follows it,
      # whatever it ends with: what comes next is text the player can see.
      SENTENCE_BREAK = /((?<=[.!?])\s+)/

      def wrap_sentences(fragment)
        document = fragment.document
        leaf_blocks(fragment).each do |block|
          groups = [ [] ]
          separators = {}
          block.children.to_a.each do |child|
            if child.text?
              text = child.text
              if hidden?(groups.last.last) && (space = text[/\A\s+/])
                separators[groups.size - 1] = space
                groups << []
                text = text.delete_prefix(space)
              end
              text.split(SENTENCE_BREAK).each_with_index do |part, index|
                next if part.empty?

                if index.odd?
                  separators[groups.size - 1] = part
                  groups << []
                else
                  groups.last << document.create_text_node(part)
                end
              end
            else
              groups.last << child
            end
          end

          block.children.each(&:unlink)
          count = 0
          groups.each_with_index do |nodes, index|
            if nodes.any? { |node| node.element? || node.text.strip.present? }
              count += 1
              sentence = document.create_element("span", "data-anchor" => "#{block["data-anchor"]}s#{count}", "class" => "sentence")
              nodes.each { |node| sentence.add_child(node) }
              block.add_child(sentence)
            else
              nodes.each { |node| block.add_child(node) }
            end
            block.add_child(document.create_text_node(separators[index])) if separators[index]
          end
        end
      end

      def hidden?(node)
        node.present? && node.element? && node["class"].in?(Message::Trick::STYLES)
      end

      # Anchored blocks with no anchored block inside them: the ones whose text a player highlights.
      def leaf_blocks(fragment)
        blocks = fragment.css(ANCHOR_TAGS.join(", ")).select { |node| node["data-anchor"] }
        blocks.reject { |block| block.css(ANCHOR_TAGS.join(", ")).any? { |inner| inner["data-anchor"] } }
      end

      def sanitize(html)
        Rails::HTML5::SafeListSanitizer.new.sanitize(html, tags: OUTPUT_TAGS, attributes: OUTPUT_ATTRIBUTES)
      end
  end
end
