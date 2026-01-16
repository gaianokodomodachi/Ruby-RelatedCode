# frozen_string_literal: true

require "webrick"
require "erb"
require "json"
require "securerandom"
require "date"
require "cgi"
require "fileutils"

APP_ROOT = File.expand_path(__dir__)
DATA_DIR = File.join(APP_ROOT, "data")
STORE_PATH = File.join(DATA_DIR, "store.json")

FOCUS_LEVELS = ["集中している", "ちょっとダラけてる", "死んでる"].freeze
REACTIONS = ["👏", "🔥", "🌱"].freeze
CHEERS = [
  "5分だけでも偉い！",
  "机に向かった時点で勝ち。",
  "今日の自分に小さな拍手を。",
  "止まってもいい、戻ってくればOK。",
  "進捗はミリ単位で十分。",
  "今の集中が未来の余裕。",
  "ゆるく続けた人が強い。",
  "開いた教科書は嘘をつかない。",
  "積み上げは裏切らない。",
  "1ページでも前進。"
].freeze

FileUtils.mkdir_p(DATA_DIR)

# Simple data store using JSON file.
def load_store
  store = if File.exist?(STORE_PATH)
            JSON.parse(File.read(STORE_PATH), symbolize_names: true)
          else
            { goals: [], focus: [] }
          end

  store[:goals] ||= []
  store[:focus] ||= []

  store[:goals].each do |goal|
    reactions = goal[:reactions] || {}
    goal[:reactions] = reactions.each_with_object({}) { |(key, value), hash| hash[key.to_s] = value }
    REACTIONS.each { |emoji| goal[:reactions][emoji] ||= 0 }
    goal[:created_at] = goal[:created_at].to_i if goal[:created_at]
    goal[:achieved_at] = goal[:achieved_at].to_i if goal[:achieved_at]
    if goal.key?(:minutes)
      minutes = goal[:minutes].to_i
      goal[:minutes] = minutes.positive? ? minutes : nil
    end
  end

  store[:focus].each do |entry|
    entry[:created_at] = entry[:created_at].to_i if entry[:created_at]
  end

  store
end

def save_store(store)
  tmp_path = STORE_PATH + ".tmp"
  File.write(tmp_path, JSON.pretty_generate(store))
  File.rename(tmp_path, STORE_PATH)
end

def today_str
  Date.today.to_s
end

def cheer_for(date)
  CHEERS[date.yday % CHEERS.length]
end

def coerce_utf8(value)
  return "" if value.nil?

  text = value.to_s.dup
  text.force_encoding("UTF-8")
  return text if text.valid_encoding?

  text.encode("UTF-8", invalid: :replace, undef: :replace, replace: "?")
end

def normalize_name(name)
  trimmed = sanitize_text(name)
  trimmed.empty? ? "匿名" : trimmed
end

def normalize_minutes(value)
  return nil if value.nil?

  digits = value.to_s.strip
  return nil if digits.empty?

  minutes = digits.to_i
  minutes.positive? ? minutes : nil
end

def sanitize_text(value)
  coerce_utf8(value).strip
end

def focus_counts(entries)
  FOCUS_LEVELS.each_with_object({}) do |level, counts|
    counts[level] = entries.count { |entry| entry[:level] == level }
  end
end

def daily_summary(store, date)
  date_str = date.to_s
  goals = store[:goals].select { |goal| goal[:date] == date_str }
  focus = store[:focus].select { |entry| entry[:date] == date_str }
  minutes_total = goals.sum { |goal| goal[:minutes].to_i }
  minutes_done = goals.select { |goal| goal[:achieved] }.sum { |goal| goal[:minutes].to_i }

  {
    date: date_str,
    goals_total: goals.size,
    goals_done: goals.count { |goal| goal[:achieved] },
    minutes_total: minutes_total,
    minutes_done: minutes_done,
    focus_counts: focus_counts(focus)
  }
end

def completion_rate(summary)
  return 0 if summary[:goals_total].zero?

  ((summary[:goals_done].to_f / summary[:goals_total]) * 100).round
end

def format_time(timestamp)
  return "-" if timestamp.nil?

  Time.at(timestamp).strftime("%H:%M")
end

def render_view(view_name, locals)
  layout_path = File.join(APP_ROOT, "views", "layout.erb")
  view_path = File.join(APP_ROOT, "views", "#{view_name}.erb")

  layout = ERB.new(File.read(layout_path))
  view = ERB.new(File.read(view_path))

  context = Object.new
  format_time_helper = method(:format_time)
  locals.each { |key, value| context.instance_variable_set("@#{key}", value) }
  context.define_singleton_method(:h) { |value| CGI.escapeHTML(coerce_utf8(value)) }
  context.define_singleton_method(:format_time) { |value| format_time_helper.call(value) }

  content = view.result(context.instance_eval { binding })
  context.instance_variable_set("@content", content)

  layout.result(context.instance_eval { binding })
end

def redirect(res, path)
  res.status = 303
  res["Location"] = path
  res.body = ""
end

server = WEBrick::HTTPServer.new(Port: 4567, BindAddress: "127.0.0.1")
server.mount "/public", WEBrick::HTTPServlet::FileHandler, File.join(APP_ROOT, "public")

server.mount_proc "/" do |req, res|
  store = load_store
  goals = store[:goals].sort_by { |goal| goal[:created_at] }.reverse
  focus_recent = store[:focus].sort_by { |entry| entry[:created_at] }.reverse.first(6)

  today = Date.today
  yesterday = today - 1
  summary_today = daily_summary(store, today)
  summary_yesterday = daily_summary(store, yesterday)

  error = sanitize_text(req.query["error"])

  res["Content-Type"] = "text/html; charset=utf-8"
  res.body = render_view(
    "index",
    {
      goals: goals,
      focus_recent: focus_recent,
      focus_levels: FOCUS_LEVELS,
      reactions: REACTIONS,
      cheer: cheer_for(today),
      today_label: today.strftime("%Y-%m-%d"),
      summary_today: summary_today,
      summary_yesterday: summary_yesterday,
      rate_today: completion_rate(summary_today),
      rate_yesterday: completion_rate(summary_yesterday),
      error: error
    }
  )
end

server.mount_proc "/goals" do |req, res|
  unless req.request_method == "POST"
    res.status = 405
    next
  end

  content = sanitize_text(req.query["content"])
  if content.empty?
    redirect(res, "/?error=goal")
    next
  end

  store = load_store
  goal = {
    id: SecureRandom.hex(4),
    name: normalize_name(req.query["name"]),
    content: content,
    minutes: normalize_minutes(req.query["minutes"]),
    created_at: Time.now.to_i,
    date: today_str,
    achieved: false,
    achieved_at: nil,
    reactions: REACTIONS.each_with_object({}) { |emoji, hash| hash[emoji] = 0 }
  }
  store[:goals] << goal
  save_store(store)

  redirect(res, "/")
end

server.mount_proc "/goals/achieve" do |req, res|
  unless req.request_method == "POST"
    res.status = 405
    next
  end

  store = load_store
  goal = store[:goals].find { |item| item[:id] == req.query["id"] }
  if goal && !goal[:achieved]
    goal[:achieved] = true
    goal[:achieved_at] = Time.now.to_i
    save_store(store)
  end

  redirect(res, "/")
end

server.mount_proc "/react" do |req, res|
  unless req.request_method == "POST"
    res.status = 405
    next
  end

  emoji = sanitize_text(req.query["emoji"])
  store = load_store
  goal = store[:goals].find { |item| item[:id] == req.query["id"] }
  if goal && REACTIONS.include?(emoji)
    goal[:reactions][emoji] = goal[:reactions][emoji].to_i + 1
    save_store(store)
  end

  redirect(res, "/")
end

server.mount_proc "/focus" do |req, res|
  unless req.request_method == "POST"
    res.status = 405
    next
  end

  level = sanitize_text(req.query["level"])
  unless FOCUS_LEVELS.include?(level)
    redirect(res, "/?error=focus")
    next
  end

  store = load_store
  focus_entry = {
    id: SecureRandom.hex(4),
    level: level,
    note: sanitize_text(req.query["note"]),
    created_at: Time.now.to_i,
    date: today_str
  }
  store[:focus] << focus_entry
  save_store(store)

  redirect(res, "/")
end

trap("INT") { server.shutdown }

puts "StudyTogether SNS running on http://127.0.0.1:4567"
server.start
