@moduledoc """
ninshou (認証, authentication) — who is asking: a person enters a service with a passkey, and there is no password anywhere.

`routes` are what a browser speaks to under `/auth`; `entrance` and
`devices_box` are the screens that speak to them. `authenticate` is a posture
over a handler, and its `mode` is one word: `passkey`, `proxy` for a service
that stands behind a login of its own, or `off`, which a service that is open
to anyone may not say.

A refusal is the same words whatever was wrong, so a stranger learns nothing
from one. The two a person can do something about say so: `stale`, prove it is
you again, and `last`, this is your only way in.

    checked_mode("passkey", true) #=> "passkey"
"""

use("eigyou/kyuuji", %i[dispatch header json request route router])
use("eigyou/shisei", %i[posture serving silent])
use("gamen", [:view])
use("jisho", [:merge])
use("kousei", %i[field one_of tune])
use("kyohi", [:raised])
use("moji", [:lower])

use(
  "ninshou/kaiin",
  %i[
    ask_to_enter
    ask_to_join
    backup_codes
    caller
    devices
    enter
    fresh?
    invite
    invite_device
    join_with
    known?
    leave
    leave_all
    prepared
    recover
    remove
    wants_name?
    with_mail
  ]
)

use("ninshou/pasukii", %i[soft_enter soft_join soft_key url_text])

use("retsu", %i[first is_empty size])
use("shinsuu", [:hex_bytes])
use("shomei", [:same?])
use("tsuuchi", %i[compose post validate])

def modes()
  %w[passkey proxy off]
end

@doc """
checked_mode: how a service asks who is there, refused when it is none of the ways, or when a door open to anyone would ask nobody.

    raised(() -> checked_mode("off", true)) #=> :bad_settings
    raised(() -> checked_mode("password", false)) #=> :bad_settings
"""
def checked_mode(mode, public)
  if not member?(mode, modes)
    raise(:bad_settings, "auth.mode is passkey, proxy or off")
  elsif public and mode == "off"
    raise(:bad_settings, "a service open to anyone asks who is there")
  end
  mode
end

@doc """
flag: how a chart offers the door: the `values` it ships with, a passkey asked of anyone, and the `schema` that refuses a public service with nobody at the door before anything is installed.

    flag[:values] #=> {mode: "passkey", public: true}
"""
def flag()
  {
    values: {mode: "passkey", public: true},
    schema: {
      type: "object",
      additionalProperties: false,
      required: %w[mode public],
      properties: {
        mode: {type: "string", enum: modes},
        public: {type: "boolean"}
      },
      not: {properties: {mode: {const: "off"}, public: {const: true}}}
    }
  }
end

@doc """
cookie: the header that keeps a session on a device: for this host alone, never read by a script, never sent from another site.

    ends_with?(cookie("t", 1), "Secure; HttpOnly; SameSite=Strict") #=> true
"""
def cookie(token, days)
  "__Host-in=#{token}; Path=/; Max-Age=#{days * 86400}; Secure; HttpOnly; SameSite=Strict"
end

@doc """
token_in: the session's token in a request's cookies, nil when there is none.

    token_in("a=b; __Host-in=t") #=> "t"
    token_in("x__Host-in=t").nil? #=> true
"""
def token_in(cookies)
  found = filter(
    (c) -> starts_with?(c, "__Host-in="),
    map(trim, split(cookies or "", ";"))
  )
  if not is_empty(found)
    replace(first(found), "__Host-in=", "")
  end
end

@doc """
given: what the entrance runs on: the `door`, a `clock`, whether an answer may be `tried` and a letter `posted` under a key, what counts one of each, how a letter is `mailed` when it is, and whether anyone may ask for an invite by mail (`signup`) or come back by it (`mail_back`). Nothing is held back and nothing is mailed until it is told to.
"""
def given(door, clock, more)
  merge(
    {
      door:,
      clock:,
      base: "/auth",
      tried: (_key) -> true,
      strike: (_key) -> nil,
      may_post: (_key) -> true,
      posted: (_key) -> nil,
      mailed: nil,
      signup: false,
      mail_back: false
    },
    more
  )
end

@doc """
refusal: the one answer to everyone who is not let in.

    refusal[:status] #=> 401
"""
def refusal()
  json(401, {refused: "no"})
end

def said_by(g, req)
  if header(req, "origin") != g[:door][:origin]
    raise(:refused, "it was sent from another page")
  end
  said = json_read(req[:body])
  if not map?(said)
    raise(:refused, "it is not an answer")
  end
  said
end

def with_cookie(g, token)
  out = json(200, {})
  assoc(
    out,
    :headers,
    assoc(
      out[:headers],
      "Set-Cookie",
      cookie(token, g[:door][:policy][:session_days])
    )
  )
end

@doc """
who_asks: the caller a request comes from, nil when it is nobody.
"""
def who_asks(g, req)
  clock = g[:clock]
  caller(g[:door], token_in(header(req, "cookie")), clock())
end

def asked(g, req)
  clock = g[:clock]
  door = g[:door]
  said = said_by(g, req)
  code = said["code"]
  if code.nil?
    json(200, {options: ask_to_enter(door, clock())})
  else
    json(
      200,
      {
        options: ask_to_join(door, code, said["name"], clock()),
        wants_name: wants_name?(door, code, clock())
      }
    )
  end
end

def let_through(g, req, through)
  may = g[:tried]
  said = said_by(g, req)
  if not known?(g[:door], said) and not may("door")
    json(429, {refused: "no"})
  else
    before = who_asks(g, req)
    token = through(said)
    if before != nil
      leave(g[:door], before)
    end
    with_cookie(g, token)
  end
end

def entered(g, req)
  clock = g[:clock]
  let_through(g, req, (said) -> enter(g[:door], said, clock()))
end

def joined(g, req)
  clock = g[:clock]
  let_through(
    g,
    req,
    (said) -> join_with(g[:door], said["code"], said, said["name"], clock())
  )
end

def for_caller(g, req, does)
  said = said_by(g, req)
  who = who_asks(g, req) or raise(:refused, "nobody is there")
  does(who, said)
end

@doc """
link: the address that lets a device join. The code stands after the `#`, which a browser sends to nobody.

    link({door: {origin: "https://h"}}, "c") #=> "https://h/#code=c"
"""
def link(g, code)
  "#{g[:door][:origin]}/#code=#{code}"
end

def left(g, req)
  for_caller(
    g,
    req,
    fn(who, _said)
      leave(g[:door], who)
      gone = json(200, {})
      assoc(gone, :headers, assoc(gone[:headers], "Set-Cookie", cookie("", 0)))
    end
  )
end

def left_all(g, req)
  clock = g[:clock]
  for_caller(
    g,
    req,
    fn(who, _said)
      if not fresh?(g[:door], who, clock())
        raise(:stale, "prove who you are again first")
      end
      leave_all(g[:door], who[:person])
      json(200, {})
    end
  )
end

def another_device(g, req)
  clock = g[:clock]
  for_caller(
    g,
    req,
    fn(who, _said)
      json(200, {link: link(g, invite_device(g[:door], who, clock()))})
    end
  )
end

def kept_keys(who, rows)
  {
    user: url_text(hex_bytes(who[:person])),
    keys: map((d) -> url_text(hex_bytes(d[:id])), rows)
  }
end

def removed(g, req)
  clock = g[:clock]
  for_caller(
    g,
    req,
    fn(who, said)
      json(
        200,
        kept_keys(who, remove(g[:door], who, to_s(said["key"]), clock()))
      )
    end
  )
end

def codes_made(g, req)
  clock = g[:clock]
  for_caller(
    g,
    req,
    (who, _said) -> json(200, {codes: backup_codes(g[:door], who, clock())})
  )
end

def recovered(g, req)
  clock = g[:clock]
  may = g[:tried]
  said = said_by(g, req)
  if not may("door")
    json(429, {refused: "no"})
  else
    json(200, {code: recover(g[:door], to_s(said["backup"]), clock())})
  end
end

@doc """
letter: what a person is written, for each thing that is told to them.

    letter("h", :joined, {made: "1Password"})[:subject] #=> "A device joined h"
"""
def letter(title, what, more)
  unasked = "If this was not you, open #{title} and remove the device."
  rows = {
    invited: {
      subject: "Your way in to #{title}",
      lines: [
        "Open this on the device you want to use. It works once, for #{more[:minutes]} minutes:",
        "",
        more[:link],
        "",
        "If you did not ask for it, do nothing: nobody can use it but you."
      ]
    },
    joined: {
      subject: "A device joined #{title}",
      lines: ["A new passkey can open it, kept by #{more[:made]}.", unasked]
    },
    recovered: {
      subject: "Your way in to #{title} was replaced",
      lines: [
        "A new passkey took the place of all the ones before, kept by #{more[:made]}.",
        "If this was not you, someone has your backup codes or your mail."
      ]
    },
    removed: {
      subject: "A device was removed from #{title}",
      lines: ["The passkey kept by #{more[:made]} no longer opens it."]
    },
    codes: {
      subject: "New backup codes for #{title}",
      lines: ["New backup codes were made, and the old ones no longer work."]
    }
  }
  get(rows, what)
end

@doc """
outbox: how the entrance mails: each letter put in a directory, from one address, for a program of its own to deliver. Answers a function of who it is for, what happened and what more there is to say.
"""
def outbox(dir, from, title, clock)
  fn(to, what, more)
    l = letter(title, what, more)
    if l != nil and to != nil
      post(
        dir,
        compose(
          {
            from:,
            to:,
            subject: l[:subject],
            text: unlines(l[:lines]),
            id: digest_hex(
              "sha256",
              "#{clock()} #{to} #{to_s(what)} #{to_s(more)}"
            ),
            at: clock()
          }
        )
      )
    end
    nil
  end
end

@doc """
notices: what a door tells, mailed to the person it happened to.
"""
def notices(mailed)
  (told) -> mailed(told[:mail], told[:what], told)
end

@doc """
mail_asked: an invite sent to an address someone typed. The answer is the same whether the address is known, unknown, or asked too often, so it says nothing of who is a member.
"""
def mail_asked(g, req)
  mail_to = g[:mailed]
  if mail_to.nil? or not g[:signup] and not g[:mail_back]
    raise(:off, "nobody is invited by mail here")
  end
  clock = g[:clock]
  may = g[:may_post]
  count = g[:posted]
  door = g[:door]
  said = said_by(g, req)
  address = lower(trim(to_s(said["mail"])))
  valid = (validate(address) rescue nil) != nil
  if valid and may(address) and may("everyone")
    count(address)
    count("everyone")
    person = with_mail(door, address)
    whom = if person != nil and g[:mail_back]
      {person:, over: true}
    elsif person.nil? and g[:signup]
      {mail: address}
    end
    if whom != nil
      mail_to(
        address,
        :invited,
        {
          link: link(g, invite(door, whom, clock())),
          minutes: door[:policy][:invite_minutes]
        }
      )
    end
  end
  json(200, {})
end

def seen(g, req)
  who = who_asks(g, req) or raise(:refused, "nobody is there")
  rows = devices(g[:door], who)
  json(
    200,
    merge(
      kept_keys(who, rows),
      {
        name: who[:name],
        devices: map(
          fn(d)
            {
              key: d[:key],
              made: d[:made],
              synced: d[:synced],
              began: d[:began],
              used: d[:used],
              here: d[:here]
            }
          end,
          rows
        )
      }
    )
  )
end

@doc """
guesses: the addresses where a wrong answer is a guess, and counts. Looking at the page while signed out is not one.

    member?("devices", guesses) #=> false
"""
def guesses()
  %w[ask enter join recover]
end

def wrong(g, word)
  if member?(word, guesses)
    strike = g[:strike]
    strike("door")
  end
  refusal
end

def answer_of(g, d, req)
  does = d[2]
  does(g, req)
rescue e
  if e.kind == :stale
    json(403, {refused: "stale"})
  elsif e.kind == :last
    json(409, {refused: "last"})
  elsif e.kind == :off
    json(404, {refused: "off"})
  else
    wrong(g, d[1])
  end
end

@doc """
doors: every address the entrance answers, by method and the word under its base.

    size(doors) #=> 11
"""
def doors()
  [
    ["POST", "ask", asked],
    ["POST", "enter", entered],
    ["POST", "join", joined],
    ["POST", "leave", left],
    ["POST", "leave-all", left_all],
    ["POST", "invite", another_device],
    ["POST", "remove", removed],
    ["POST", "codes", codes_made],
    ["POST", "recover", recovered],
    ["POST", "mail", mail_asked],
    ["GET", "devices", seen]
  ]
end

@doc """
routes: the entrance as routes, for a router of the service that has them.
"""
def routes(g)
  map(
    (d) -> route(d[0], "#{g[:base]}/#{d[1]}", (req) -> answer_of(g, d, req)),
    doors
  )
end

def proxied(opts, req)
  known = opts[:proxy_secret]
  said = header(req, "x-auth-secret")
  name = header(req, "x-auth-user")
  if string?(known) and
      size(chars(known)) >= 32 and
      string?(said) and
      same?(digest_hex("sha256", said), digest_hex("sha256", known)) and
      name != nil and
      name != ""
    {person: name, name:, mail: header(req, "x-auth-mail")}
  end
end

def asker(g, mode, opts, req)
  if mode == "proxy"
    proxied(opts, req)
  else
    who_asks(g, req)
  end
end

@doc """
authenticate: the posture that asks who sent a request. `opts` names the addresses that are `open` to everyone, by a function of the path, whether the service is `public`, and the `proxy_secret` a login in front of it sends. The handler finds who it is in the request's `caller`.
"""
def authenticate(g, opts)
  posture(
    :authenticate,
    [field(:mode, one_of(modes))],
    {mode: "passkey"},
    fn(settings, _sink)
      mode = checked_mode(settings[:mode], opts[:public] or false)
      open? = opts[:open] or ((_path) -> false)
      fn(handler)
        fn(req)
          path = req[:path]
          ours = mode == "passkey" and starts_with?(path, "#{g[:base]}/")
          if mode == "off"
            handler(assoc(req, :caller, nil))
          else
            who = asker(g, mode, opts, req)
            if who != nil or ours or open?(path)
              handler(assoc(req, :caller, who))
            else
              refusal
            end
          end
        end
      end
    end
  )
end

def line(words)
  view(:p, {}, [words])
end

def when_it_is(part, children)
  view(:div, {data_seam: "part", data_value: part, hidden: true}, children)
end

def button(does, words)
  view(:button, {type: "button", data_seam: "do", data_value: does}, [words])
end

def written(label, attributes)
  view(:label, {}, [label, view(:input, attributes, [])])
end

@doc """
entrance: the screen a visitor who is not in sees: a button for a passkey, a new one for whoever came with a code, and a way back when the door has one.
"""
def entrance(g)
  door = g[:door]
  by_mail = g[:mailed] != nil and (g[:signup] or g[:mail_back])
  value = json_stringify(
    {
      base: g[:base],
      refused: "That did not open it.",
      spent: "This link was used or is too old. Ask for a new one.",
      wrote: "If the address can be used, a letter is on its way."
    }
  )
  view(
    :div,
    {data_seam: "passkey", data_value: value},
    append(
      [
        when_it_is(
          "enter",
          append(
            [button("enter", "Open with your passkey")],
            if by_mail
              [
                written("Mail", {type: "email", name: "mail"}),
                button("mail", "Send me a link")
              ]
            else
              []
            end,
            if door[:policy][:backup]
              [
                written("Backup code", {type: "text", name: "backup"}),
                button("recover", "Use a backup code")
              ]
            else
              []
            end
          )
        ),
        when_it_is(
          "join",
          [
            line("Make a passkey for #{door[:title]}. 1Password can keep it."),
            view(
              :div,
              {data_seam: "part", data_value: "name", hidden: true},
              [written("Your name", {type: "text", name: "name"})]
            ),
            button("join", "Make a passkey")
          ]
        )
      ],
      [view(:p, {role: "status"}, [])]
    )
  )
end

@doc """
devices_box: the screen of a visitor who is in: their devices, one more, and the ways out.
"""
def devices_box(g)
  value = json_stringify(
    {
      base: g[:base],
      here: "this one",
      copied: "copied between your devices",
      drop: "Remove",
      last: "This is your only way in, so it stays.",
      refused: "That was not done."
    }
  )
  view(
    :div,
    {data_seam: "devices", data_value: value},
    append(
      [
        view(:ul, {aria_label: "Your devices"}, []),
        button("invite", "Add a device")
      ],
      if g[:door][:policy][:backup]
        [button("codes", "Make backup codes")]
      else
        []
      end,
      [
        button("leave", "Sign out"),
        button("leave-all", "Sign out everywhere"),
        view(:p, {role: "status"}, [])
      ]
    )
  )
end

def a_key(n)
  soft_key(digest_hex("sha256", "s#{n}"), digest_hex("sha256", "n#{n}"))
end

def a_place(more)
  now = cell(1000)
  mails = cell([])
  strikes = cell(0)
  clock = () -> cell_get(now)
  mailed = fn(to, what, more_said)
    cell_put(mails, append(cell_get(mails), [[to, what, more_said]]))
  end
  door = prepared(
    temp_dir("place"),
    "https://h.example",
    {title: "h", policy: {backup: true}, tell: notices(mailed)}
  )
  g = given(
    door,
    clock,
    merge(
      {
        mailed:,
        strike: (_k) -> cell_put(strikes, cell_get(strikes) + 1),
        tried: (_k) -> cell_get(strikes) < 20
      },
      more
    )
  )
  shown = route("GET", "/me", (r) -> json(200, {name: r[:caller][:name]}))
  site = router(append(routes(g), [shown]))
  handler = (r) -> dispatch(site, r)
  opts = {public: true, open: (path) -> path == "/"}
  served = serving([authenticate(g, opts)], [], silent, handler)
  {g:, now:, mails:, strikes:, handler: served[:handler]}
end

def goes(p, method, path, headers, said)
  handle = p[:handle] or p[:handler]
  handle(
    merge(request(method, path, ""), {headers:, body: json_stringify(said)})
  )
end

def tells(p, word, headers, said)
  goes(
    p,
    "POST",
    "/auth/#{word}",
    append([%w[origin https://h.example]], headers),
    said
  )
end

def read_of(out)
  json_read(out[:body])
end

def cookie_of(out)
  [["cookie", first(split(out[:headers]["Set-Cookie"], ";"))]]
end

def comes(p, code, key, headers)
  options = read_of(tells(p, "ask", [], {code:, name: "Ada"}))["options"]
  answer = soft_join(key, options, "https://h.example")
  tells(p, "join", headers, merge(answer, {"code" => code, "name" => "Ada"}))
end

def signs(p, key, headers)
  options = read_of(tells(p, "ask", [], {}))["options"]
  tells(p, "enter", headers, soft_enter(key, options, "https://h.example", 0))
end

def code_in(text)
  split(split(text, "#code=")[1], line_break)[0]
end

test "a person signs up by a mailed link, signs in, and signs out", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({signup: true})
  assert tells(p, "mail", [], {mail: " Ada@H.example "})[:status] == 200
  mail = cell_get(p[:mails])[0]
  assert mail[0] == "ada@h.example"
  code = code_in(mail[2][:link])
  assert read_of(tells(p, "ask", [], {code:}))["wants_name"]
  joined = comes(p, code, a_key(1), [])
  assert joined[:status] == 200
  assert read_of(goes(p, "GET", "/me", cookie_of(joined), {}))["name"] == "Ada"
  assert tells(p, "ask", [], {code:})[:status] == 401
  back = signs(p, a_key(1), [])
  assert back[:status] == 200
  assert tells(p, "leave", cookie_of(back), {})[:status] == 200
  assert goes(p, "GET", "/me", cookie_of(back), {})[:status] == 401
end

test "nobody without a passkey is told anything, in the same words", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  comes(p, invite(p[:g][:door], {}, 1000), a_key(1), [])
  guess = [%w[cookie __Host-in=guess]]
  tries = [
    goes(p, "GET", "/me", [], {}),
    goes(p, "GET", "/me", guess, {}),
    goes(p, "GET", "/nothing", [], {}),
    goes(p, "GET", "/auth/devices", guess, {}),
    tells(p, "enter", [], {}),
    tells(p, "enter", [], [1]),
    tells(p, "join", [], {code: "x"}),
    tells(p, "ask", [], {code: "x"}),
    tells(p, "invite", guess, {}),
    tells(p, "remove", guess, {key: "x"}),
    tells(p, "codes", guess, {}),
    tells(p, "recover", [], {backup: "x"}),
    tells(p, "leave-all", guess, {}),
    goes(p, "POST", "/auth/ask", [%w[origin https://other]], {}),
    goes(p, "POST", "/auth/ask", [], {})
  ]
  assert distinct(map((r) -> [r[:status], r[:body]], tries)) ==
    [[401, "{\"refused\":\"no\"}"]]
end

test "a letter is promised in the same words to everyone, and sent to few", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  counts = cell({})
  p = a_place(
    {
      signup: true,
      may_post: (k) -> (get(cell_get(counts), k) or 0) < 2,
      posted: fn(k)
        cell_put(
          counts,
          assoc(cell_get(counts), k, (get(cell_get(counts), k) or 0) + 1)
        )
      end
    }
  )
  comes(p, invite(p[:g][:door], {mail: "in@h.example"}, 1000), a_key(1), [])
  sent = size(cell_get(p[:mails]))
  out = map(
    (m) -> tells(p, "mail", [], {mail: m}),
    ["in@h.example", "not mail", "new@h.example", "new@h.example"]
  )
  assert distinct(map((r) -> [r[:status], r[:body]], out)) == [[200, "{}"]]
  assert size(cell_get(p[:mails])) == sent + 1
  shut = a_place({})
  assert tells(shut, "mail", [], {mail: "a@h.example"})[:status] == 404
end

test "mail brings a person back only where it was told it may, and the old devices are out", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({mail_back: true})
  comes(p, invite(p[:g][:door], {mail: "ada@h.example"}, 1000), a_key(1), [])
  tells(p, "mail", [], {mail: "ada@h.example"})
  mails = cell_get(p[:mails])
  code = code_in(mails[size(mails) - 1][2][:link])
  assert comes(p, code, a_key(2), [])[:status] == 200
  assert signs(p, a_key(1), [])[:status] == 401
  assert signs(p, a_key(2), [])[:status] == 200
end

test "a device is added and removed after a fresh proof, and its keeper is told what is left", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  one = cookie_of(comes(p, invite(p[:g][:door], {}, 1000), a_key(1), []))
  more = read_of(tells(p, "invite", one, {}))["link"]
  two = cookie_of(comes(p, code_in(more), a_key(2), []))
  listed = read_of(goes(p, "GET", "/auth/devices", one, {}))
  assert size(listed["devices"]) == 2
  other = first(filter((d) -> not d["here"], listed["devices"]))["key"]
  cell_put(p[:now], 1000 + 6 * 60000)
  late = tells(p, "remove", one, {key: other})
  assert [late[:status], read_of(late)["refused"]] == [403, "stale"]
  assert tells(p, "leave-all", one, {})[:status] == 403
  again = cookie_of(signs(p, a_key(1), one))
  assert goes(p, "GET", "/me", one, {})[:status] == 401
  left_over = read_of(tells(p, "remove", again, {key: other}))
  assert left_over["keys"] == [url_text(hex_bytes(a_key(1)[:id]))]
  assert goes(p, "GET", "/me", two, {})[:status] == 401
  mine = first(read_of(goes(p, "GET", "/auth/devices", again, {}))["devices"])
  assert tells(p, "remove", again, {key: mine["key"]})[:status] == 409
  assert tells(p, "leave-all", again, {})[:status] == 200
  assert goes(p, "GET", "/me", again, {})[:status] == 401
end

test "a backup code leads to a new passkey", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  one = cookie_of(comes(p, invite(p[:g][:door], {}, 1000), a_key(1), []))
  codes = read_of(tells(p, "codes", one, {}))["codes"]
  code = read_of(tells(p, "recover", [], {backup: codes[3]}))["code"]
  assert comes(p, code, a_key(2), [])[:status] == 200
  assert tells(p, "recover", [], {backup: codes[3]})[:status] == 401
end

test "too many wrong tries hold back strangers, and never a device that joined", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  comes(p, invite(p[:g][:door], {}, 1000), a_key(1), [])
  map((_i) -> goes(p, "GET", "/auth/devices", [], {}), range(30))
  assert cell_get(p[:strikes]) == 0
  bad = map((_i) -> tells(p, "enter", [], {id: "ff"})[:status], range(25))
  assert take(20, bad) == map((_i) -> 401, range(20))
  assert drop(20, bad) == map((_i) -> 429, range(5))
  assert tells(p, "recover", [], {backup: "x"})[:status] == 429
  assert signs(p, a_key(1), [])[:status] == 200
end

test "a login in front is believed only with its secret, and off is never public", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  known = digest_hex("sha256", "proxy")
  behind = fn(proxy_secret)
    posture_of = authenticate(p[:g], {proxy_secret:})
    get(
      serving(
        [posture_of],
        [tune(:authenticate, "default", {mode: "proxy"})],
        silent,
        (r) -> json(200, {name: r[:caller][:name]})
      ),
      :handler
    )
  end
  asks = (h, headers) -> h(assoc(request("GET", "/me", ""), :headers, headers))
  named = [%w[x-auth-user ada]]
  right = append(named, [["x-auth-secret", known]])
  assert asks(behind(known), right)[:status] == 200
  assert asks(behind(known), named)[:status] == 401
  assert asks(behind(known), append(named, [%w[x-auth-secret x]]))[:status] ==
    401
  assert asks(behind(""), append(named, [["x-auth-secret", ""]]))[:status] ==
    401
  assert asks(behind(nil), right)[:status] == 401
  open = fn(public)
    get(
      serving(
        [authenticate(p[:g], {public:})],
        [tune(:authenticate, "default", {mode: "off"})],
        silent,
        (_r) -> json(200, {})
      ),
      :handler
    )
  end
  assert asks(open(false), [])[:status] == 200
  assert raised(() -> open(true)) == :bad_settings
end

test "a setting written wrong leaves the door closed", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  p = a_place({})
  asks = fn(said)
    s = serving(
      [authenticate(p[:g], {public: true})],
      [tune(:authenticate, "default", said)],
      silent,
      (_r) -> json(200, {})
    )
    handle = s[:handler]
    handle(request("GET", "/me", ""))[:status]
  end
  assert map(asks, [{mode: "pass"}, {mod: "off"}, {mode: ""}]) ==
    [401, 401, 401]
end

test "a chart offers every way the door knows, and none that leaves a public service open"
  f = flag
  assert f[:schema][:properties][:mode][:enum] == modes
  assert checked_mode(f[:values][:mode], f[:values][:public]) == "passkey"
  refused = f[:schema][:not][:properties]
  assert raised(
    () -> checked_mode(refused[:mode][:const], refused[:public][:const])
  ) == :bad_settings
end

test "a letter goes in the outbox for what a person is told, and nothing for a sign-in", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  dir = temp_dir("letters")
  mailed = outbox(dir, "door@h.example", "h", () -> 5)
  map(
    (w) -> mailed("ada@h.example", w, {link: "l", minutes: 1, made: "k"}),
    %i[invited joined recovered removed codes entered]
  )
  mailed(nil, :joined, {made: "k"})
  assert size(walk_dir(dir)) == 5
end

test "a screen offers only the ways the door has"
  door = {title: "h", policy: {backup: false}}
  plain = to_s(
    entrance(
      {door:, base: "/auth", mailed: nil, signup: true, mail_back: false}
    )
  )
  assert not contains?(plain, "Backup")
  assert not contains?(plain, "Mail")
  full = to_s(
    entrance(
      {
        door: {title: "h", policy: {backup: true}},
        base: "/auth",
        mailed: (_a, _b, _c) -> nil,
        signup: true,
        mail_back: false
      }
    )
  )
  assert contains?(full, "Backup")
  assert contains?(full, "Mail")
end

test "the box of a visitor's devices offers backup codes only where they work"
  box = fn(backup)
    to_s(devices_box({door: {title: "h", policy: {backup:}}, base: "/auth"}))
  end
  assert contains?(box(true), "Make backup codes")
  assert not contains?(box(false), "backup")
  assert contains?(box(false), "Sign out everywhere")
end
