# One playable round for Blue: an inbox (or a phone) full of messages to deal with, or (signals) a
# queue of intercepts to decode. par_minutes is the target time for the speed bonus, and how long the
# briefing says a mission takes.
# For the MVP every mission is authored by the system playing Red.
class Mission < ApplicationRecord
  enum :kind, { inbox: "inbox", messages: "messages", signals: "signals" }, prefix: true, validate: true
  enum :difficulty, { beginner: "beginner", intermediate: "intermediate", advanced: "advanced" }, validate: true
  enum :author_side, { red: "red" }, prefix: :authored_by, validate: true
  enum :author_type, { system: "system", player: "player" }, prefix: :authored_by, validate: true

  belongs_to :track
  has_many :messages, -> { order(:position) }, dependent: :destroy
  has_many :hints, -> { order(:position) }, dependent: :destroy
  has_many :intercepts, -> { order(:position) }, dependent: :destroy
  has_many :mission_attempts, dependent: :restrict_with_exception

  scope :published, -> { where(published: true) }
  # Published missions on published tracks and paths: the only ones a briefing shows or a player can start.
  scope :playable, -> { published.joins(track: :path).merge(Track.published).merge(Path.published) }
  # Playable missions in the order the paths page lists them.
  scope :in_play_order, -> { playable.reorder("paths.position", "tracks.position", "missions.position") }

  validates :slug, presence: true, uniqueness: true
  validates :title, :briefing, :learning_summary, presence: true
  validates :par_minutes, numericality: { only_integer: true, greater_than: 0 }

  def to_param
    slug
  end

  # The real sites the player can go to themselves, each with a neutral id, name and url. SECRET: which
  # messages one can settle, and the message each thing waiting there is about, stay on the server.
  def bookmark(id)
    bookmarks.find { |bookmark| bookmark["id"] == id } if id
  end

  # Whether the AI assistant is on this mission. The importer makes sure it can summarise every message,
  # or none.
  def assistant?
    messages.any? { |message| message.summary.present? }
  end

  # Every private detail in play: the persona card's, then those learned from messages (Mission::Detail).
  def details
    Mission::Detail::CARD + messages.flat_map(&:learned_details)
  end

  def detail(key)
    details.find { |detail| detail.key == key.to_s }
  end

  # Whether any message needs or wants a detail, so the details rules apply.
  def asks_for_details?
    messages.any? { |message| message.needs.any? || message.wants.any? }
  end
end
