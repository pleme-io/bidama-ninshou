@moduledoc """
The whole door walked in real browsers: each device is a browser of its own with a passkey keeper of its own, the demo is the service, and its letters go through a mail server on this machine.

With the word `postbox`, a port and a file, this program is that mail server:
it keeps each message as a line of JSON in the file.

    letters("/no/such/file") #=> []
"""

use(
  "burauza/soujuu",
  %i[beside closed device go settles shows started told waited]
)

use("jisho", [:merge])
use("moji", [:lines])
use("retsu", %i[first last size])
use("tsuuchi", %i[channel deliver parse send_mail])
use("tsuuchi/posuto", %i[opened_at taken])

@doc """
ports: The ports of this test.
"""
def ports()
  {door: 28490, post: 28491}
end

@doc """
base: The address of the door.
"""
def base()
  "http://localhost:#{ports[:door]}"
end

@doc """
letters: what the postbox was given so far, each with its reader, its subject and its text.
"""
def letters(file)
  if path_exists(file)
    map(json_read, filter((l) -> l != "", lines(read_file(file))))
  else
    []
  end
end

@doc """
postbox: Takes letters in, and keeps them in a file.
"""
def postbox(box, file, held)
  got = map(
    fn(text)
      m = parse(text)
      json_stringify(
        {to: m[:headers]["to"], subject: m[:subject], text: m[:text]}
      )
    end,
    taken(box, nil)
  )
  all = append(held, got)
  write_file("#{file}.new", unlines(all))
  rename_file("#{file}.new", file)
  postbox(box, file, all)
end

@doc """
main: Runs the postbox when this file is started as one.
"""
def main()
  if argv != [] and argv[0] == "postbox"
    box = opened_at(to_int(argv[1]))
    write_file(argv[2], "")
    postbox(box, argv[2], [])
  end
end

@doc """
here: A path inside the repository.
"""
def here(path)
  path_join(getenv("GEN_ROOT", "."), path)
end

@doc """
up?: Whether something listens on a port.
"""
def up?(port)
  conn = tcp_connect("127.0.0.1:#{port}", 500) rescue nil
  if not conn.nil?
    tcp_close(conn)
    true
  end
end

@doc """
place: Starts the door and the postbox in a directory of their own.
"""
def place()
  dir = temp_dir("walk")
  file = path_join(dir, "letters")
  state = path_join(dir, "state")
  mkdir_p(state)
  post = beside(
    [
      self_exe,
      "run",
      here("tests/walk.b"),
      "postbox",
      to_s(ports[:post]),
      file
    ],
    [],
    path_join(dir, "post.log")
  )
  served = beside(
    [self_exe, "run", here("apps/ninshou-demo.b")],
    [
      ["NINSHOU_DOOR__ORIGIN", base],
      ["NINSHOU_DOOR__LISTEN", "127.0.0.1:#{ports[:door]}"],
      ["NINSHOU_DOOR__STATE_DIR", state]
    ],
    path_join(dir, "door.log")
  )
  p = {
    dir:,
    file:,
    outbox: path_join(state, "outbox"),
    pids: [post, served],
    devices: cell([])
  }
  ready = fn()
    if path_exists(file) and up?(ports[:door])
      true
    end
  end
  if waited(ready, 60000).nil?
    said = map((n) -> read_file(path_join(dir, n)), %w[door.log post.log])
    left(p)
    raise(:not_started, unlines(said))
  end
  p
end

@doc """
left: Closes the devices, stops the processes and removes the directory.
"""
def left(p)
  map(closed, cell_get(p[:devices]))
  map((pid) -> exec_capture("kill", pid), p[:pids])
  rm_rf(p[:dir])
end

@doc """
a_device: A new browser that can keep passkeys.
"""
def a_device(p)
  n = size(cell_get(p[:devices]))
  t = started(%w[chromium --no-sandbox], path_join(p[:dir], "device-#{n}"), {})
  cell_put(p[:devices], append(cell_get(p[:devices]), [t]))
  merge(t, {keeper: device(t)})
end

@doc """
mailed: The letter with this subject, when it has arrived.
"""
def mailed(p, subject)
  ch = channel({host: "127.0.0.1", port: ports[:post], kept: "none"})
  found = waited(
    fn()
      deliver(p[:outbox], (m) -> send_mail(ch, m), now_ms, 3)
      those = filter((l) -> contains?(l["subject"], subject), letters(p[:file]))
      if those != []
        last(those)
      end
    end,
    10000
  )
  if found.nil?
    raise(:no_letter, "no letter says #{json_stringify(subject)}")
  end
  found
end

@doc """
link_in: The link that lets a person in, found in a letter.
"""
def link_in(text)
  first(
    filter(
      (word) -> contains?(word, "/#code="),
      split(replace(text, line_break, " "), " ")
    )
  )
end

@doc """
quoted: A text as JavaScript writes it.
"""
def quoted(text)
  json_stringify(text)
end

@doc """
in_seam: The part of a page that belongs to a seam.
"""
def in_seam(seam, rest)
  "document.querySelector('[data-seam=#{seam}] #{rest}')"
end

@doc """
press: Presses a button, as a person does.
"""
def press(t, seam, does)
  told(t, "Page.bringToFront", {})
  shows(t, "#{in_seam(seam, "[data-seam=do][data-value=\"#{does}\"]")}.click()")
end

@doc """
type_in: Types into a field.
"""
def type_in(t, name, text)
  shows(
    t,
    "document.querySelector('input[name=#{name}]').value=#{quoted(text)}"
  )
end

@doc """
says: Waits until a seam's status says a text.
"""
def says(t, seam, part)
  settles(
    t,
    "#{in_seam(seam, "[role=status]")}.textContent.includes(#{quoted(part)})",
    true
  )
end

@doc """
part_shown: Waits until a part of the page is shown.
"""
def part_shown(t, part)
  settles(
    t,
    "!document.querySelector('[data-seam=part][data-value=#{part}]').hidden",
    true
  )
end

@doc """
part_hidden: Waits until a part of the page is hidden.
"""
def part_hidden(t, part)
  settles(
    t,
    "document.querySelector('[data-seam=part][data-value=#{part}]').hidden",
    true
  )
end

@doc """
is_in: Waits until the page knows this person.
"""
def is_in(t, who)
  settles(t, "fetch('/me').then(r=>r.json()).then(v=>v.name||null)", who)
end

@doc """
is_out: Waits until the page knows nobody.
"""
def is_out(t)
  settles(t, "fetch('/me').then(r=>r.status)", 401)
end

@doc """
devices_listed: Waits until this many devices are listed.
"""
def devices_listed(t, n)
  settles(t, "document.querySelectorAll('[data-seam=devices] li').length", n)
end

@doc """
passkeys: The passkeys a browser keeps.
"""
def passkeys(t)
  get(
    told(t, "WebAuthn.getCredentials", {authenticatorId: t[:keeper]}),
    "credentials"
  )
end

@doc """
joined: A person who joined by letter and passkey.
"""
def joined(p, name, mail)
  t = a_device(p)
  go(t, "#{base}/")
  type_in(t, "mail", mail)
  press(t, "passkey", "mail")
  says(t, "passkey", "on its way")
  link = link_in(mailed(p, "Your way in")["text"])
  go(t, link)
  part_shown(t, "name")
  type_in(t, "name", name)
  press(t, "passkey", "join")
  is_in(t, name)
  [t, link]
end

@doc """
walked: Runs a walk in a place of its own, and clears it after.
"""
def walked(f)
  p = place
  begin
    f(p)
  ensure
    left(p)
  end
end

test "every loop is walked in a real browser", {
  kind: :integration,
  allow: %i[clock entropy environment filesystem network process]
}
  walked(
    fn(p)
      got = joined(p, "Ada", "ada@demo.example")
      a = got[0]
      assert not contains?(shows(a, "location.href"), "code")
      assert not contains?(shows(a, "document.cookie"), "in=")
      devices_listed(a, 1)
      assert first(passkeys(a))["userName"] == "Ada"
      assert contains?(mailed(p, "A device joined")["to"], "ada@demo.example")

      b = a_device(p)
      go(b, got[1])
      says(b, "passkey", "used or is too old")
      go(b, "#{base}/#code=ffff")
      says(b, "passkey", "used or is too old")

      press(a, "devices", "leave")
      is_out(a)
      unchecked = {authenticatorId: a[:keeper], isUserVerified: false}
      told(a, "WebAuthn.setUserVerified", unchecked)
      press(a, "passkey", "enter")
      says(a, "passkey", "did not open")
      is_out(a)
      told(
        a,
        "WebAuthn.setUserVerified",
        merge(unchecked, {isUserVerified: true})
      )
      press(a, "passkey", "enter")
      is_in(a, "Ada")

      press(a, "devices", "invite")
      says(a, "devices", "/#code=")
      go(
        b,
        link_in(shows(a, "#{in_seam("devices", "[role=status]")}.textContent"))
      )
      part_shown(b, "join")
      part_hidden(b, "name")
      press(b, "passkey", "join")
      is_in(b, "Ada")
      go(a, "#{base}/")
      devices_listed(a, 2)
      shows(
        a,
        "[...document.querySelectorAll('[data-seam=devices] li')].find(l=>!/this one/.test(l.textContent)).querySelector('button').click()"
      )
      devices_listed(a, 1)
      is_out(b)
      press(b, "passkey", "enter")
      says(b, "passkey", "did not open")
      is_out(b)
      mailed(p, "was removed")
      shows(a, "#{in_seam("devices", "li button")}.click()")
      says(a, "devices", "only way in")
      press(a, "devices", "leave-all")
      is_out(a)
    end
  )
end

test "a lost device is replaced by a backup code in a real browser, and a copied one is refused", {
  kind: :integration,
  allow: %i[clock entropy environment filesystem network process]
}
  walked(
    fn(p)
      a = joined(p, "Ada", "ada@demo.example")[0]
      press(a, "devices", "codes")
      listed = "[...document.querySelectorAll('[data-seam=devices] [role=status] code')].map(c=>c.textContent)"
      settles(a, "#{listed}.length", 10)
      code = first(shows(a, listed))

      c = a_device(p)
      go(c, "#{base}/")
      type_in(c, "backup", code)
      press(c, "passkey", "recover")
      part_shown(c, "join")
      press(c, "passkey", "join")
      is_in(c, "Ada")
      is_out(a)
      mailed(p, "was replaced")

      d = a_device(p)
      go(d, "#{base}/")
      type_in(d, "backup", code)
      press(d, "passkey", "recover")
      says(d, "passkey", "did not open")

      told(
        d,
        "WebAuthn.addCredential",
        {authenticatorId: d[:keeper], credential: first(passkeys(c))}
      )
      press(c, "devices", "leave")
      is_out(c)
      press(c, "passkey", "enter")
      is_in(c, "Ada")
      press(d, "passkey", "enter")
      says(d, "passkey", "did not open")
      is_out(d)

      held_back = shows(
        d,
        "(async()=>{let s;for(let i=0;i<24;i++)s=(await fetch('/auth/enter',{method:'POST',body:'{\"id\":\"ff\"}'})).status;return s})()"
      )
      assert held_back == 429
      press(c, "devices", "leave")
      is_out(c)
      press(c, "passkey", "enter")
      is_in(c, "Ada")
    end
  )
end
