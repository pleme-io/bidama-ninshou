@moduledoc """
ninshou/kaiin (会員, roster) — who may come in: the people, their passkeys, their sessions, and the codes that let one more in.

A person comes in by an `invite`, a code that works once and soon ends, and
leaves a passkey: `join`. From then on the passkey signs a fresh question each
time: `enter`. Both answer a token for the browser to keep, and `caller` says
whose it is. What is risky asks for a proof made just now: `fresh?`. A lost
device is a backup code away, when the service allows it: `recover`.

Everything is a small file under one directory, and none of them opens the
door: a passkey's file holds its public half, and an invite, a session and a
backup code are kept as digests. What may happen once is done by moving a
file, which one of two at the same moment can do and the other cannot.

`tell` is told of each thing that happened, so a service can write to the
person it happened to.

    digits_of(3) #=> "000003"
"""

use("jisho", [:merge])
use("kyohi", [:raised])

use("moji", [:lower])

use(
  "ninshou/pasukii",
  %i[passkey_accept passkey_ask passkey_verify soft_enter soft_join soft_key]
)

use("retsu", %i[chunk find_first last size])
use("shinsuu", [:bytes_hex])

@doc """
policy: how the door behaves unless it is told otherwise: how long a session lasts and may rest, how long a proof is fresh, how long an invite works, how many devices a person has, and whether backup codes open the door.

    policy[:fresh_minutes] #=> 5
"""
def policy()
  {
    session_days: 30,
    rest_days: 7,
    fresh_minutes: 5,
    invite_minutes: 10,
    most_devices: 10,
    backup: false
  }
end

@doc """
digits_of: a number as six digits.

    digits_of(42) #=> "000042"
"""
def digits_of(n)
  last_of(6, "000000#{n}")
end

def last_of(n, text)
  cs = chars(text)
  join(drop(size(cs) - n, cs), "")
end

def refuse(why)
  raise(:refused, why)
end

def areas()
  %w[people keys invites sessions backups spent]
end

@doc """
prepared: the door made ready: its directory, the address it is at, the title a device shows, its policy and whom it tells. The seal its questions carry is made once.
"""
def prepared(dir, origin, opts)
  if not starts_with?(origin, "https://") and
      not starts_with?(origin, "http://localhost")
    raise(:bad_settings, "a passkey works at an https address")
  end
  map((a) -> mkdir_p(path_join(dir, a)), areas)
  seal = path_join(dir, "seal")
  if not is_file?(seal)
    put_file(seal, fresh_hex(32))
  end
  {
    dir:,
    origin:,
    title: opts[:title] or "this page",
    seal: trim(read_file(seal)),
    policy: merge(policy, opts[:policy] or {}),
    tell: opts[:tell] or ((_what) -> nil)
  }
end

def fresh_hex(n)
  bytes_hex(random_bytes(n))
end

def put_file(path, text)
  made = "#{path}.#{fresh_hex(6)}.new"
  write_file(made, text)
  rename_file(made, path)
end

def digest_of(text)
  digest_hex("sha256", text)
end

def at(door, area, name)
  path_join(path_join(door[:dir], area), name)
end

def keep(door, area, name, value)
  put_file(at(door, area, name), json_stringify(value))
end

@doc """
held: what is kept under a name, nil when nothing is. A file that is there and cannot be read is an error, never an absence: a key taken for gone would be dropped by its keeper too.
"""
def held(door, area, name)
  path = at(door, area, name)
  text = read_file(path) rescue nil
  if text != nil
    json_read(text)
  elsif is_file?(path)
    raise(:unreadable, "a file of the door cannot be read")
  end
end

def drop_one(door, area, name)
  rm_rf(at(door, area, name))
end

def all_of(door, area)
  paths = filter(
    (p) -> not contains?(last(split(p, "/")), "."),
    walk_dir(path_join(door[:dir], area))
  )
  filter(
    (e) -> e[1] != nil,
    map(
      fn(p)
        name = last(split(p, "/"))
        [name, held(door, area, name)]
      end,
      paths
    )
  )
end

@doc """
take_once: what was kept under a name, given to one asker alone. The file is moved away first, and a second mover finds nothing.
"""
def take_once(door, area, name)
  from = at(door, area, name)
  to = "#{from}.#{fresh_hex(6)}.taken"
  moved = begin
    rename_file(from, to)
    true
  rescue _e
    false
  end
  if moved
    value = json_read(read_file(to))
    rm_rf(to)
    value
  end
end

@doc """
first_to?: whether this is the first use of a name. A directory with a file in it cannot be moved over another, so of two at the same moment one is first.
"""
def first_to?(door, name, ends)
  made = at(door, "spent", "#{fresh_hex(6)}.new")
  mkdir_p(made)
  write_file(path_join(made, "ends"), to_s(ends))
  begin
    rename_file(made, at(door, "spent", name))
    true
  rescue _e
    rm_rf(made)
    false
  end
end

def ended_dropped(door, now)
  map(
    fn(p)
      if (to_int(trim(read_file(p))) or 0) <= now
        rm_rf(dir_of(p))
      end
    end,
    walk_dir(path_join(door[:dir], "spent"))
  )
  map(
    fn(area)
      map(
        fn(e)
          if e[1]["ends"] <= now
            drop_one(door, area, e[0])
          end
        end,
        all_of(door, area)
      )
    end,
    %w[invites sessions]
  )
end

def dir_of(path)
  parts = split(path, "/")
  join(take(size(parts) - 1, parts), "/")
end

def minutes(n)
  n * 60000
end

def days(n)
  n * 86_400_000
end

def told(door, what, person, more)
  tell = door[:tell]
  tell(
    merge(
      {what:, person: person["id"], name: person["name"], mail: person["mail"]},
      more
    )
  )
end

@doc """
invite: a code that lets one device join, once and for a while. `whom` is a new person's `name` and `mail`, either of which may be left out, or the `person` a further device is for. Only the code's digest is kept.
"""
def invite(door, whom, now)
  code = fresh_hex(20)
  person = whom[:person]
  keep(
    door,
    "invites",
    digest_of(code),
    {
      "person" => person or fresh_hex(16),
      "new" => person.nil?,
      "name" => whom[:name],
      "mail" => whom[:mail],
      "over" => whom[:over] or false,
      "ends" => now + minutes(door[:policy][:invite_minutes])
    }
  )
  code
end

@doc """
wants_name?: whether whoever holds a code is still to say their name.
"""
def wants_name?(door, code, now)
  found = invited(door, code, now)
  held(door, "people", found["person"]).nil? and found["name"].nil?
end

@doc """
with_mail: the person a mail address belongs to, nil when it is nobody's.
"""
def with_mail(door, mail)
  hit = find_first((e) -> e[1]["mail"] == mail, all_of(door, "people"))
  if hit != nil
    hit[1]["id"]
  end
end

def invited(door, code, now)
  found = held(door, "invites", digest_of(to_s(code)))
  if found.nil? or found["ends"] <= now
    refuse("the code is not one that works")
  end
  found
end

def name_for(door, found, name)
  person = held(door, "people", found["person"])
  said = trim(to_s(name or ""))
  if person != nil
    person["name"]
  elsif found["name"] != nil
    found["name"]
  elsif said != "" and size(chars(said)) <= 64
    said
  else
    door[:title]
  end
end

@doc """
ask_to_join: the options for a browser whose person holds a code that works: a new passkey under the person's name, and none on a device that has one.
"""
def ask_to_join(door, code, name, now)
  found = invited(door, code, now)
  passkey_ask(
    :join,
    {
      origin: door[:origin],
      seal: door[:seal],
      now:,
      fresh: fresh_hex(16),
      title: door[:title],
      person: {id: found["person"], name: name_for(door, found, name)},
      held: if found["over"]
        []
      else
        map((k) -> k[1]["id"], keys_of(door, found["person"]))
      end
    }
  )
end

@doc """
ask_to_enter: the options for a browser whose person has a passkey. They are the same for everyone, so they say nothing of who does.
"""
def ask_to_enter(door, now)
  passkey_ask(
    :enter,
    {origin: door[:origin], seal: door[:seal], now:, fresh: fresh_hex(16)}
  )
end

def asks(door, now)
  {seal: door[:seal], origin: door[:origin], now:}
end

def spend_question(door, challenge, now)
  if not first_to?(door, digest_of(challenge), now + minutes(3))
    refuse("that question was answered already")
  end
end

def keys_of(door, person)
  filter((e) -> e[1]["person"] == person, all_of(door, "keys"))
end

@doc """
join_with: a device joined for a code that works: its passkey kept, and a token for the browser. The code is spent by one device alone. One that recovers a person takes the place of every device and session there was.
"""
def join_with(door, code, given, name, now)
  found = invited(door, code, now)
  made = passkey_accept(asks(door, now), given)
  if held(door, "keys", digest_of(made[:id])) != nil
    refuse("that key joined already")
  end
  before = keys_of(door, found["person"])
  if not found["over"] and size(before) >= door[:policy][:most_devices]
    refuse("that is more devices than a person has")
  end
  spend_question(door, made[:challenge], now)
  take_once(door, "invites", digest_of(to_s(code))) or
    refuse("the code is not one that works")
  person = held(door, "people", found["person"]) or
    {
      "id" => found["person"],
      "name" => name_for(door, found, name),
      "mail" => found["mail"],
      "began" => now
    }
  keep(door, "people", person["id"], person)
  if found["over"]
    map((k) -> drop_one(door, "keys", k[0]), before)
    leave_all(door, person["id"])
  end
  keep(
    door,
    "keys",
    digest_of(made[:id]),
    {
      "id" => made[:id],
      "person" => person["id"],
      "public" => made[:public],
      "counter" => made[:counter],
      "synced" => made[:synced],
      "made" => made[:made],
      "began" => now,
      "used" => now
    }
  )
  told(
    door,
    if found["over"]
      :recovered
    else
      :joined
    end,
    person,
    {made: made[:made], at: now}
  )
  start(door, person["id"], digest_of(made[:id]), now)
end

@doc """
known?: whether an answer names a passkey that joined. A stranger cannot guess one, so a person who has one is never held back with the strangers.
"""
def known?(door, given)
  held(door, "keys", digest_of(to_s(given["id"]))) != nil
end

@doc """
enter: a token for a person whose passkey signed this page's question, each question once.
"""
def enter(door, given, now)
  name = digest_of(to_s(given["id"]))
  key = held(door, "keys", name)
  if key.nil?
    refuse("no such key joined")
  end
  after = passkey_verify(
    asks(door, now),
    given,
    {id: key["id"], public: key["public"], counter: key["counter"]}
  )
  spend_question(door, after[:challenge], now)
  person = held(door, "people", key["person"]) or refuse("nobody has that key")
  keep(
    door,
    "keys",
    name,
    merge(
      key,
      {"counter" => after[:counter], "synced" => after[:synced], "used" => now}
    )
  )
  token = start(door, person["id"], name, now)
  told(door, :entered, person, {made: key["made"], at: now})
  token
end

@doc """
start: a session for a person, and the token that names it. Only the token's digest is kept.
"""
def start(door, person, key, now)
  ended_dropped(door, now)
  token = fresh_hex(32)
  keep(
    door,
    "sessions",
    digest_of(token),
    {
      "person" => person,
      "key" => key,
      "proved" => now,
      "seen" => now,
      "ends" => now + days(door[:policy][:session_days])
    }
  )
  token
end

@doc """
alive?: whether a session is inside both its lifetimes: it did not end, and it did not rest too long.

    alive?({"ends" => 10, "seen" => 0}, 1, 5) #=> true
    alive?({"ends" => 10, "seen" => 0}, 1, 10) #=> false
    alive?({"ends" => 200000000, "seen" => 0}, 1, 86400000) #=> false
"""
def alive?(session, rest_days, now)
  now < session["ends"] and now < session["seen"] + days(rest_days)
end

@doc """
caller: whose token it is: the person, the session and the key it was opened with; nil for a token that opens nothing. A session whose key was removed is over.
"""
def caller(door, token, now)
  if string?(token) and token != ""
    name = digest_of(token)
    session = held(door, "sessions", name)
    if session != nil and alive?(session, door[:policy][:rest_days], now)
      person = held(door, "people", session["person"])
      key = held(door, "keys", session["key"])
      if person != nil and key != nil
        if now - session["seen"] > minutes(60)
          keep(door, "sessions", name, assoc(session, "seen", now))
        end
        {
          person: person["id"],
          name: person["name"],
          mail: person["mail"],
          key: session["key"],
          proved: session["proved"],
          session: name
        }
      end
    end
  end
end

@doc """
fresh?: whether a caller proved who they are recently enough for something risky.

    fresh?({policy: {fresh_minutes: 5}}, {proved: 0}, 299999) #=> true
    fresh?({policy: {fresh_minutes: 5}}, {proved: 0}, 300000) #=> false
"""
def fresh?(door, who, now)
  now - who[:proved] < minutes(door[:policy][:fresh_minutes])
end

def need_fresh(door, who, now)
  if not fresh?(door, who, now)
    raise(:stale, "prove who you are again first")
  end
end

@doc """
leave: one session over.
"""
def leave(door, who)
  drop_one(door, "sessions", who[:session])
end

@doc """
leave_all: every session of a person over, on every device.
"""
def leave_all(door, person)
  map(
    fn(e)
      if e[1]["person"] == person
        drop_one(door, "sessions", e[0])
      end
    end,
    all_of(door, "sessions")
  )
end

@doc """
devices: the passkeys of a person, the last used first: who keeps each, when it joined and was used, and whether it is the one they entered with.
"""
def devices(door, who)
  rows = map(
    fn(e)
      {
        key: e[0],
        id: e[1]["id"],
        made: e[1]["made"],
        synced: e[1]["synced"],
        began: e[1]["began"],
        used: e[1]["used"],
        here: e[0] == who[:key]
      }
    end,
    keys_of(door, who[:person])
  )
  reverse(sort_keyed((r) -> r[:used], rows))
end

@doc """
invite_device: a code for one more device of the caller, who proved who they are just now.
"""
def invite_device(door, who, now)
  need_fresh(door, who, now)
  invite(door, {person: who[:person]}, now)
end

@doc """
remove: a device of the caller removed, and every session it opened with it. The last one stays: without it nobody could come back in.
"""
def remove(door, who, key, now)
  need_fresh(door, who, now)
  mine = devices(door, who)
  gone = find_first((d) -> d[:key] == key, mine)
  if gone.nil?
    refuse("no such device of yours")
  end
  if size(mine) == 1
    raise(:last, "it is your only way in")
  end
  drop_one(door, "keys", key)
  map(
    fn(e)
      if e[1]["key"] == key
        drop_one(door, "sessions", e[0])
      end
    end,
    all_of(door, "sessions")
  )
  told(
    door,
    :removed,
    held(door, "people", who[:person]),
    {made: gone[:made], at: now}
  )
  devices(door, who)
end

def need_backup(door)
  if not door[:policy][:backup]
    raise(:off, "backup codes do not open this door")
  end
end

@doc """
backup_codes: ten codes that each let the caller back in once, shown now and never again. They take the place of the ones before.
"""
def backup_codes(door, who, now)
  need_backup(door)
  need_fresh(door, who, now)
  map(
    fn(e)
      if e[1]["person"] == who[:person]
        drop_one(door, "backups", e[0])
      end
    end,
    all_of(door, "backups")
  )
  codes = map((_i) -> grouped(fresh_hex(10)), range(10))
  map(
    fn(c)
      keep(door, "backups", digest_of(plain(c)), {"person" => who[:person]})
    end,
    codes
  )
  told(door, :codes, held(door, "people", who[:person]), {made: nil, at: now})
  codes
end

def grouped(text)
  join(map((g) -> join(g, ""), chunk(chars(text), 5)), "-")
end

@doc """
plain: a code as it was made, however a person typed it.

    plain(" 0a1B2-c3 ") #=> "0a1b2c3"
"""
def plain(code)
  replace(replace(lower(to_s(code)), "-", ""), " ", "")
end

@doc """
recover: a backup code spent for an invite. The device that joins with it takes the place of the lost ones.
"""
def recover(door, code, now)
  need_backup(door)
  found = take_once(door, "backups", digest_of(plain(code)))
  if found.nil?
    refuse("the code is not one that works")
  end
  invite(door, {person: found["person"], over: true}, now)
end

@doc """
forget_all: everyone forgotten, with every device and session. Answers how many devices there were.
"""
def forget_all(door)
  n = size(all_of(door, "keys"))
  map(
    fn(a)
      rm_rf(path_join(door[:dir], a))
      mkdir_p(path_join(door[:dir], a))
    end,
    areas
  )
  n
end

def a_door(opts)
  prepared(
    temp_dir("door"),
    "https://h.example",
    merge({title: "h", policy: {backup: true}}, opts)
  )
end

def key_n(n)
  soft_key(digest_of("secret #{n}"), digest_of("name #{n}"))
end

def comes(door, code, key, now)
  options = ask_to_join(door, code, "Ada", now)
  join_with(door, code, soft_join(key, options, door[:origin]), "Ada", now)
end

def signs(door, key, now)
  soft_enter(key, ask_to_enter(door, now), door[:origin], 0)
end

def why(f)
  f()
  "nothing"
rescue e
  e.message
end

def files_say?(door, text)
  size(
    filter(
      (p) -> contains?(p, text) or contains?(read_file(p), text),
      walk_dir(door[:dir])
    )
  ) > 0
end

test "a person joins with an invite, once and in time, and enters with the passkey alone", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  code = invite(door, {}, 0)
  assert not files_say?(door, code)
  options = ask_to_join(door, code, " Ada ", 1)
  assert options["user"]["name"] == "Ada"
  answer = soft_join(key_n(1), options, door[:origin])
  assert raised(() -> join_with(door, "", answer, "Ada", 1)) == :refused
  assert raised(() -> join_with(door, "../seal", answer, "Ada", 1)) == :refused
  assert raised(() -> join_with(door, code, answer, "Ada", minutes(10))) ==
    :refused
  assert raised(() -> ask_to_join(door, code, "Ada", minutes(10))) == :refused
  assert ask_to_join(door, code, "Ada", minutes(10) - 1) != nil
  token = join_with(door, code, answer, "Ada", 1)
  assert not files_say?(door, token)
  assert caller(door, token, 2)[:name] == "Ada"
  assert raised(() -> comes(door, code, key_n(2), 2)) == :refused
  assert caller(door, enter(door, signs(door, key_n(1), 5), 6), 7)[:name] ==
    "Ada"
  assert raised(() -> enter(door, signs(door, key_n(2), 5), 6)) == :refused
end

test "an answer opens the door once, so one that was overheard opens nothing", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  comes(door, invite(door, {}, 0), key_n(1), 1)
  answer = signs(door, key_n(1), 5)
  assert string?(enter(door, answer, 6))
  assert contains?(why(() -> enter(door, answer, 7)), "answered already")
end

test "of two at the same moment, one is first", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  assert first_to?(door, "a", 10)
  assert not first_to?(door, "a", 10)
  assert first_to?(door, "b", 10)
  keep(door, "backups", "c", {"person" => "p"})
  assert take_once(door, "backups", "c") == {"person" => "p"}
  assert take_once(door, "backups", "c").nil?
end

test "a session ends, rests only so long, and is over with its key", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({policy: {session_days: 30, rest_days: 7}})
  token = comes(door, invite(door, {}, 0), key_n(1), 0)
  assert caller(door, token, days(6)) != nil
  assert caller(door, token, days(12)) != nil
  assert caller(door, token, days(20)).nil?
  assert caller(door, nil, 1).nil?
  assert caller(door, "", 1).nil?
  assert caller(door, "../seal", 1).nil?
  busy = enter(door, signs(door, key_n(1), 1), 2)
  map((d) -> assert caller(door, busy, days(d)) != nil, range(1, 30))
  assert caller(door, busy, days(30) + 2).nil?
  other = enter(door, signs(door, key_n(1), 5), 6)
  who = caller(door, other, 7)
  leave(door, who)
  assert caller(door, other, 8).nil?
  orphan = enter(door, signs(door, key_n(1), 7), 8)
  drop_one(door, "keys", caller(door, orphan, 9)[:key])
  assert caller(door, orphan, 10).nil?
  keep(door, "sessions", "old", {"person" => "p", "ends" => 5})
  comes(door, invite(door, {}, 9), key_n(4), 10)
  assert held(door, "sessions", "old").nil?
end

test "what is risky asks for a proof made just now", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  who = caller(door, comes(door, invite(door, {}, 0), key_n(1), 0), 1)
  late = minutes(5)
  assert raised(() -> invite_device(door, who, late)) == :stale
  assert raised(() -> remove(door, who, who[:key], late)) == :stale
  assert raised(() -> backup_codes(door, who, late)) == :stale
  assert string?(invite_device(door, who, late - 1))
end

test "a removed device is out at once, and the last one stays", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  first_in = comes(door, invite(door, {}, 0), key_n(1), 0)
  who = caller(door, first_in, 1)
  assert raised(() -> remove(door, who, who[:key], 1)) == :last
  second_in = comes(door, invite_device(door, who, 1), key_n(2), 2)
  assert caller(door, second_in, 3)[:person] == who[:person]
  assert size(devices(door, who)) == 2
  lost = caller(door, second_in, 3)[:key]
  assert size(remove(door, who, lost, 4)) == 1
  assert caller(door, second_in, 5).nil?
  assert caller(door, first_in, 5) != nil
  assert raised(() -> enter(door, signs(door, key_n(2), 5), 6)) == :refused
  stranger = caller(door, comes(door, invite(door, {}, 6), key_n(3), 6), 7)
  assert raised(() -> remove(door, stranger, who[:key], 7)) == :refused
end

test "a person has only so many devices", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({policy: {most_devices: 1}})
  who = caller(door, comes(door, invite(door, {}, 0), key_n(1), 0), 1)
  code = invite_device(door, who, 1)
  assert contains?(why(() -> comes(door, code, key_n(2), 2)), "more devices")
end

test "a backup code brings a person back once, and the lost devices are out", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  token = comes(door, invite(door, {}, 0), key_n(1), 0)
  who = caller(door, token, 1)
  codes = backup_codes(door, who, 1)
  assert size(codes) == 10
  assert not files_say?(door, plain(codes[0]))
  back = comes(door, recover(door, " #{codes[0]} ", 2), key_n(2), 3)
  assert caller(door, back, 4)[:person] == who[:person]
  assert caller(door, token, 4).nil?
  assert raised(() -> enter(door, signs(door, key_n(1), 5), 6)) == :refused
  assert raised(() -> recover(door, codes[0], 5)) == :refused
  again = caller(door, back, 4)
  backup_codes(door, again, 5)
  assert raised(() -> recover(door, codes[1], 6)) == :refused
end

test "backup codes open nothing unless the door was told they may", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({policy: {}})
  who = caller(door, comes(door, invite(door, {}, 0), key_n(1), 0), 1)
  assert raised(() -> backup_codes(door, who, 1)) == :off
  assert raised(() -> recover(door, "x", 1)) == :off
end

test "each thing that happens is told, with whom to write to", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  heard = cell([])
  door = a_door({tell: (w) -> cell_put(heard, append(cell_get(heard), [w]))})
  code = invite(door, {name: "Ada", mail: "ada@h.example"}, 0)
  who = caller(door, comes(door, code, key_n(1), 0), 1)
  enter(door, signs(door, key_n(1), 1), 2)
  comes(door, invite_device(door, who, 2), key_n(2), 3)
  remove(door, who, digest_of(key_n(2)[:id]), 4)
  comes(door, recover(door, backup_codes(door, who, 4)[0], 5), key_n(3), 6)
  assert map((w) -> w[:what], cell_get(heard)) ==
    %i[joined entered joined removed codes recovered]
  assert distinct(map((w) -> w[:mail], cell_get(heard))) == ["ada@h.example"]
end

test "a file that cannot be read is never taken for a key that is gone", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  token = comes(door, invite(door, {}, 0), key_n(1), 0)
  who = caller(door, token, 1)
  write_bytes(at(door, "keys", who[:key]), [255])
  assert raised(() -> devices(door, who)) != nil
  assert raised(() -> caller(door, token, 1)) != nil
end

test "a code says whether a name is still to be given, and mail finds its person", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  code = invite(door, {mail: "ada@h.example"}, 0)
  assert wants_name?(door, code, 1)
  who = caller(door, comes(door, code, key_n(1), 1), 2)
  assert not wants_name?(door, invite_device(door, who, 2), 3)
  assert not wants_name?(door, invite(door, {name: "Bo"}, 2), 3)
  assert with_mail(door, "ada@h.example") == who[:person]
  assert with_mail(door, "bo@h.example").nil?
end

test "everyone can be forgotten, and the seal is made once", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  token = comes(door, invite(door, {}, 0), key_n(1), 0)
  assert known?(door, {"id" => key_n(1)[:id]})
  assert forget_all(door) == 1
  assert caller(door, token, 1).nil?
  assert not known?(door, {"id" => key_n(1)[:id]})
  assert prepared(door[:dir], door[:origin], {})[:seal] == door[:seal]
  assert raised(() -> prepared(door[:dir], "http://h.example", {})) ==
    :bad_settings
end

test "what has ended is forgotten, and what has not is kept", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  assert first_to?(door, "old", 10)
  assert first_to?(door, "new", minutes(20))
  gone = invite(door, {}, 0)
  ended_dropped(door, minutes(10))
  assert first_to?(door, "old", 10)
  assert not first_to?(door, "new", minutes(20))
  assert held(door, "invites", digest_of(gone)).nil?
end

test "one person's codes, sessions and passkeys are no other's", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  ada = comes(door, invite(door, {name: "Ada"}, 0), key_n(1), 1)
  bea = join_with(
    door,
    invite(door, {name: "Bea"}, 0),
    soft_join(
      key_n(2),
      ask_to_join(door, invite(door, {name: "Bea"}, 0), nil, 1),
      door[:origin]
    ),
    nil,
    1
  )
  assert caller(door, bea, 2)[:name] == "Bea"
  assert raised(() -> comes(door, invite(door, {}, 0), key_n(1), 2)) == :refused
  hers = backup_codes(door, caller(door, bea, 2), 2)
  backup_codes(door, caller(door, ada, 2), 2)
  assert recover(door, retsu::first(hers), 3) != nil
  leave_all(door, caller(door, ada, 3)[:person])
  assert caller(door, ada, 4).nil?
  assert caller(door, bea, 4) != nil
end

test "who gives no name is called by the door's", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  door = a_door({})
  options = ask_to_join(door, invite(door, {}, 0), nil, 1)
  assert options["user"]["name"] == "h"
end
