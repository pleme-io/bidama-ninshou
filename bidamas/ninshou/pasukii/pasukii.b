@moduledoc """
ninshou/pasukii (パスキー, passkey) — what a page asks a passkey, and what its answer proves.

`question` makes a challenge that names its kind and its end and is sealed, so
nothing is kept for it. `passkey_ask` wraps one in the options a browser is
given. `passkey_accept` reads an enrolment and `passkey_verify` a sign-in, each
from the bytes the device made: the key, its name and its counter are read
there, never from what the browser says beside them. Everything that costs
nothing is checked before a signature is.

A `soft_key` is a passkey made of data. It answers as a real one does, so a
page is tested to its last check with no browser.

    url_text([251, 255]) #=> "-_8"
"""

use("jisho", [:merge])
use("kyohi", [:raised])
use("retsu", %i[first index_of last size])
use("shinsuu", %i[base64_alphabet bytes_base64 bytes_hex hex_bytes])
use("shomei", %i[mac same? verify?])

@doc """
url_text: bytes as base64 text that is safe in an address, as a browser writes a challenge.

    url_text([1]) #=> "AQ"
"""
def url_text(bytes)
  replace(replace(replace(bytes_base64(bytes), "+", "-"), "/", "_"), "=", "")
end

def refuse(why)
  raise(:refused, why)
end

def alphabet()
  chars(replace(replace(join(as_letters, ""), "+", "-"), "/", "_"))
end

def as_letters()
  map((i) -> base64_alphabet[i], range(64))
end

@doc """
url_bytes: the bytes a browser wrote with `url_text`.

    url_bytes("-_8") #=> [251, 255]
    raised(() -> url_bytes("a b")) #=> :refused
"""
def url_bytes(text)
  letters = alphabet
  out = reduce(
    fn(acc, c)
      at = index_of(letters, c)
      if at.nil? or at < 0
        refuse("that is not base64 text")
      end
      bits = acc[:bits] + 6
      held = acc[:held] * 64 + at
      if bits >= 8
        unit = shift_left(1, bits - 8)
        {
          held: held % unit,
          bits: bits - 8,
          bytes: append(acc[:bytes], [floor(held / unit)])
        }
      else
        {held:, bits:, bytes: acc[:bytes]}
      end
    end,
    {held: 0, bits: 0, bytes: []},
    chars(text)
  )
  out[:bytes]
end

@doc """
question: a challenge of one kind that ends at `ends`, sealed so nothing is kept for it.

    asked?("s", :enter, question("s", :enter, 9, "00"), 8) #=> true
    asked?("s", :enter, question("s", :enter, 9, "00"), 9) #=> false
    asked?("s", :enter, question("s", :join, 9, "00"), 8) #=> false
    asked?("t", :enter, question("s", :enter, 9, "00"), 8) #=> false
"""
def question(seal, kind, ends, fresh)
  body = "#{kind}.#{ends}.#{fresh}"
  url_text(text_bytes("#{body}.#{mac(body, seal, :sha256)}"))
end

@doc """
asked?: whether a challenge is one this page asked, for this kind of answer, and is still in time.

    asked?("s", :enter, "", 0) #=> false
"""
def asked?(seal, kind, challenge, now)
  parts = split(bytes_text(url_bytes(challenge)) or "", ".")
  if size(parts) != 4
    false
  else
    body = join(take(3, parts), ".")
    same?(mac(body, seal, :sha256), parts[3]) and
      parts[0] == to_s(kind) and
      (to_int(parts[1]) or 0) > now
  end
end

@doc """
host_of: the host of a page's address, which is the name its passkeys are kept under.

    host_of("https://a.example:8443") #=> "a.example"
"""
def host_of(origin)
  first(split(last(split(origin, "://")), ":"))
end

def two_minutes()
  120_000
end

@doc """
passkey_ask: the options a browser is given: for `:join` a new passkey for `person` (its `id` in hex and its `name`), refused by a device that holds one of `held` already; for `:enter` any passkey of this page. Either way the device checks who holds it.

    passkey_ask(:enter, {origin: "https://h", seal: "s", now: 0, fresh: "00"})["userVerification"] #=> "required"
"""
def passkey_ask(kind, opts)
  challenge = question(
    opts[:seal],
    kind,
    opts[:now] + two_minutes,
    opts[:fresh]
  )
  host = host_of(opts[:origin])
  if kind == :enter
    {
      "challenge" => challenge,
      "rpId" => host,
      "timeout" => two_minutes,
      "userVerification" => "required"
    }
  else
    person = opts[:person]
    {
      "challenge" => challenge,
      "rp" => {"id" => host, "name" => opts[:title]},
      "user" => {
        "id" => url_text(hex_bytes(person[:id])),
        "name" => person[:name],
        "displayName" => person[:name]
      },
      "pubKeyCredParams" => [{"type" => "public-key", "alg" => -7}],
      "excludeCredentials" => map(
        (id) -> {"type" => "public-key", "id" => url_text(hex_bytes(id))},
        opts[:held]
      ),
      "authenticatorSelection" => {
        "residentKey" => "required",
        "requireResidentKey" => true,
        "userVerification" => "required"
      },
      "attestation" => "none",
      "timeout" => two_minutes
    }
  end
end

def bytes_at(given, name)
  text = get(given, to_s(name))
  if not string?(text) or text == "" or size(chars(text)) > 8192
    refuse("#{name} is missing or too long")
  end
  hex_bytes(text) or refuse("#{name} is not hex")
end

def slice_of(bytes, from, many)
  take(many, drop(from, bytes))
end

def big_end(bytes)
  reduce((acc, b) -> acc * 256 + b, 0, bytes)
end

def flag?(flags, bit)
  bit_and(flags, bit) != 0
end

@doc """
device_said: what a device's own part of an answer says: the host's digest, whether a person was `there` and was `checked`, whether the key may be copied to other devices and `synced` is so now, and its counter.

    device_said(append(repeated_zero(32), [29, 0, 0, 1, 0]))[:counter] #=> 256
"""
def device_said(bytes)
  if size(bytes) < 37
    refuse("the device said too little")
  end
  flags = bytes[32]
  {
    host: bytes_hex(take(32, bytes)),
    there: flag?(flags, 1),
    checked: flag?(flags, 4),
    synced: flag?(flags, 16),
    names_a_key: flag?(flags, 64),
    counter: big_end(slice_of(bytes, 33, 4))
  }
end

def repeated_zero(n)
  map((_i) -> 0, range(n))
end

@doc """
heard: an answer once everything that costs nothing was checked: that it answers this kind of question of this page, at this address, in time, and that the device checked who held it. What it signs, and what the device said.
"""
def heard(asks, kind, given)
  said_bytes = bytes_at(given, :said)
  device = bytes_at(given, :device)
  said = json_read(bytes_text(said_bytes) or "") rescue nil
  if not map?(said)
    refuse("the browser's part is not an answer")
  end
  wanted = {enter: "webauthn.get", join: "webauthn.create"}
  if said["type"] != get(wanted, kind)
    refuse("it answers another kind of question")
  end
  if said["origin"] != asks[:origin] or said["crossOrigin"] == true
    refuse("it was given at another address")
  end
  challenge = to_s(said["challenge"])
  if not asked?(asks[:seal], kind, challenge, asks[:now])
    refuse("this page did not ask it, or it is too late")
  end
  told = device_said(device)
  if told[:host] != digest_hex("sha256", host_of(asks[:origin]))
    refuse("the device answered another page")
  end
  if not told[:there] or not told[:checked]
    refuse("the device did not check who holds it")
  end
  {
    challenge:,
    device:,
    told:,
    signed: append(device, hex_bytes(digest_hex("sha256", said_bytes)))
  }
end

def key_head()
  hex_bytes("a5010203262001215820")
end

def key_middle()
  hex_bytes("225820")
end

@doc """
key_of: the public key in the bytes a device describes it with, a point of P-256 as hex. Any other kind of key, and one with a word more or less, is refused.

    raised(() -> key_of([1, 2])) #=> :refused
"""
def key_of(bytes)
  if size(bytes) != 77 or
      take(10, bytes) != key_head or
      slice_of(bytes, 42, 3) != key_middle
    refuse("the key is not one of P-256")
  end
  "04#{bytes_hex(slice_of(bytes, 10, 32))}#{bytes_hex(drop(45, bytes))}"
end

@doc """
makers: the keepers of passkeys this page can name, by the number each puts beside a key it makes.

    get(makers, "bada5566a7aa401fbd9645619a55120d") #=> "1Password"
"""
def makers()
  {
    "bada5566a7aa401fbd9645619a55120d" => "1Password",
    "fbfc3007154e4ecc8c0b6e020557d7bd" => "Apple Passwords",
    "ea9b8d664d011d213ce4b6b48cb575d4" => "Google Password Manager",
    "d548826e79b4db40a3d811116f7e8349" => "Bitwarden"
  }
end

@doc """
passkey_accept: the credential an enrolment made: its `id`, its public key, its counter, whether it is copied between devices, and who `made` it when that is known. `asks` holds the page's `seal` and `origin`, and `now`.
"""
def passkey_accept(asks, given)
  h = heard(asks, :join, given)
  rest_of = drop(37, h[:device])
  if not h[:told][:names_a_key] or size(rest_of) < 18
    refuse("the device named no key")
  end
  long = big_end(slice_of(rest_of, 16, 2))
  if long < 16 or long > 1023
    refuse("the key's name is not of a right length")
  end
  id = bytes_hex(slice_of(rest_of, 18, long))
  if id != given["id"]
    refuse("the browser and the device name different keys")
  end
  {
    id:,
    public: key_of(drop(18 + long, rest_of)),
    counter: h[:told][:counter],
    synced: h[:told][:synced],
    made: get(makers, bytes_hex(take(16, rest_of))) or "a passkey",
    challenge: h[:challenge]
  }
end

@doc """
passkey_verify: the credential after a sign-in it signed, its counter moved on. A counter that did not grow says the key was copied outside its keeper, and is refused as `:cloned`; one that is always zero counts nothing.
"""
def passkey_verify(asks, given, credential)
  h = heard(asks, :enter, given)
  if given["id"] != credential[:id]
    refuse("another key answered")
  end
  if not signed?(h[:signed], given, credential[:public])
    refuse("the device did not sign it")
  end
  now_at = h[:told][:counter]
  if (now_at > 0 or credential[:counter] > 0) and now_at <= credential[:counter]
    raise(:cloned, "the key's counter went back")
  end
  merge(
    credential,
    {counter: now_at, synced: h[:told][:synced], challenge: h[:challenge]}
  )
end

def signed?(bytes, given, public)
  signature = bytes_hex(bytes_at(given, :signature))
  verify?(bytes, signature, public) rescue false
end

@doc """
soft_key: a passkey made of data, from the 32 bytes of its secret in hex and the 16 or more of its name.
"""
def soft_key(secret, id)
  {secret:, id:, public: p256_keypair(secret)[1]}
end

def browser_said(kind, origin, challenge)
  text_bytes(json_stringify({type: "webauthn.#{kind}", challenge:, origin:}))
end

def device_bytes(origin, flags, counter)
  append(
    hex_bytes(digest_hex("sha256", host_of(origin))),
    [
      flags,
      floor(counter / 16_777_216) % 256,
      floor(counter / 65536) % 256,
      floor(counter / 256) % 256,
      counter % 256
    ]
  )
end

@doc """
soft_join: how a soft key answers the options of an enrolment, at an address.
"""
def soft_join(key, options, origin)
  id = hex_bytes(key[:id])
  point = hex_bytes(key[:public])
  {
    "id" => key[:id],
    "said" => bytes_hex(browser_said("create", origin, options["challenge"])),
    "device" => bytes_hex(
      append(
        device_bytes(origin, 93, 0),
        hex_bytes("bada5566a7aa401fbd9645619a55120d"),
        [floor(size(id) / 256), size(id) % 256],
        id,
        key_head,
        slice_of(point, 1, 32),
        key_middle,
        drop(33, point)
      )
    )
  }
end

@doc """
soft_enter: how a soft key answers the options of a sign-in, at an address, with its counter at `counter`.
"""
def soft_enter(key, options, origin, counter)
  said = browser_said("get", origin, options["challenge"])
  device = device_bytes(origin, 29, counter)
  {
    "id" => key[:id],
    "said" => bytes_hex(said),
    "device" => bytes_hex(device),
    "signature" => p256_sign(
      key[:secret],
      append(device, hex_bytes(digest_hex("sha256", said)))
    )
  }
end

def a_key()
  soft_key(
    "c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721",
    "00112233445566778899aabbccddeeff"
  )
end

def a_page(now)
  {seal: "s", origin: "https://h.example", now:}
end

def ask_of(kind)
  passkey_ask(
    kind,
    merge(
      a_page(0),
      {fresh: "00", title: "h", person: {id: "0a0b", name: "Ada"}, held: []}
    )
  )
end

def joined_key()
  answer = soft_join(a_key, ask_of(:join), "https://h.example")
  passkey_accept(a_page(1), answer)
end

def why(f)
  f()
  "nothing"
rescue e
  e.message
end

test "an enrolment gives the key the device made, and who keeps it"
  got = joined_key
  assert got[:id] == a_key[:id]
  assert got[:public] == a_key[:public]
  assert got[:made] == "1Password"
  assert got[:synced]
end

test "a sign-in is good for the key that signed it, and only at this page, in time and with its holder checked"
  origin = "https://h.example"
  held = joined_key
  good = soft_enter(a_key, ask_of(:enter), origin, 0)
  assert passkey_verify(a_page(1), good, held)[:counter] == 0
  other = soft_key(repeat_text("11", 32), a_key[:id])
  forged = soft_enter(other, ask_of(:enter), origin, 0)
  unchecked = hex_bytes(good["device"])
  flags = append(take(32, unchecked), [25], drop(33, unchecked))
  far = soft_enter(a_key, ask_of(:enter), "https://h.example.evil", 0)
  framed = bytes_hex(
    text_bytes(
      json_stringify(
        {
          type: "webauthn.get",
          challenge: ask_of(:enter)["challenge"],
          origin:,
          crossOrigin: true
        }
      )
    )
  )
  cases = [
    [forged, "did not sign it"],
    [assoc(good, "signature", "00"), "did not sign it"],
    [assoc(good, "signature", "zz"), "not hex"],
    [dissoc(good, "signature"), "missing"],
    [assoc(good, "id", "0c"), "another key"],
    [assoc(good, "device", bytes_hex(flags)), "who holds it"],
    [assoc(good, "device", "00"), "too little"],
    [assoc(good, "device", far["device"]), "another page"],
    [assoc(good, "said", "00"), "not an answer"],
    [assoc(good, "said", framed), "another address"],
    [far, "another address"],
    [soft_enter(a_key, ask_of(:join), origin, 0), "did not ask it"],
    [soft_enter(a_key, {"challenge" => "cXFx"}, origin, 0), "did not ask it"],
    [soft_join(a_key, ask_of(:join), origin), "another kind"]
  ]
  map(
    fn(c)
      said = why(() -> passkey_verify(a_page(1), c[0], held))
      assert contains?(said, c[1])
    end,
    cases
  )
  late = why(() -> passkey_verify(a_page(two_minutes), good, held))
  assert contains?(late, "too late")
end

def repeat_text(text, n)
  join(map((_i) -> text, range(n)), "")
end

test "a key whose counter goes back was copied, and one that never counts is not"
  origin = "https://h.example"
  at = fn(n, was)
    passkey_verify(
      a_page(1),
      soft_enter(a_key, ask_of(:enter), origin, n),
      assoc(joined_key, :counter, was)
    )
  end
  assert at(70000, 69999)[:counter] == 70000
  assert at(0, 0)[:counter] == 0
  assert raised(() -> at(5, 5)) == :cloned
  assert raised(() -> at(0, 5)) == :cloned
end

test "an enrolment names one key of the right kind, the same one the browser names"
  origin = "https://h.example"
  good = soft_join(a_key, ask_of(:join), origin)
  device = hex_bytes(good["device"])
  put = fn(at, b)
    bytes_hex(append(take(at, device), [b], drop(at + 1, device)))
  end
  cases = [
    [assoc(good, "id", "ff"), "different keys"],
    [assoc(good, "device", put(75, 4)), "P-256"],
    [assoc(good, "device", put(113, 4)), "P-256"],
    [assoc(good, "device", "#{good["device"]}00"), "P-256"],
    [assoc(good, "device", put(54, 2)), "right length"],
    [assoc(good, "device", put(32, 29)), "named no key"],
    [assoc(good, "device", bytes_hex(take(50, device))), "named no key"]
  ]
  map(
    (c) -> assert contains?(why(() -> passkey_accept(a_page(1), c[0])), c[1]),
    cases
  )
end

test "a browser is asked for a passkey it can find again, checked, and not one the person has"
  options = passkey_ask(
    :join,
    merge(
      a_page(0),
      {
        fresh: "00",
        title: "torihiki",
        person: {id: "0a0b", name: "Ada"},
        held: ["ff"]
      }
    )
  )
  assert options["authenticatorSelection"]["residentKey"] == "required"
  assert options["authenticatorSelection"]["userVerification"] == "required"
  assert options["rp"] == {"id" => "h.example", "name" => "torihiki"}
  assert options["user"]["id"] == "Cgs"
  assert options["excludeCredentials"][0]["id"] == "_w"
end
