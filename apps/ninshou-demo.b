@moduledoc """
ninshou-demo: the smallest service with the whole door on it: sign up by a mailed link, sign in, devices, backup codes, sign out. It is what a browser is pointed at to try every loop, and the pattern to copy into a service.

Its settings are the app `ninshou`'s: `door.origin`, `door.listen`,
`door.state_dir`, `door.from`, and `auth.mode` with `auth.public`. With the
word `invite` it prints an address that lets one device join.
"""

use("burauza", [:loader])
use("eigyou/kyuuji", %i[dispatch json response route router serve_supervised])
use("eigyou/shisei", %i[serving silent])
use("gamen", %i[page view])
use("kousei", [:tune])
use("kyoujin", %i[allowed? kept limiter strike])

use(
  "ninshou",
  %i[
    authenticate
    checked_mode
    devices_box
    entrance
    given
    link
    notices
    outbox
    routes
  ]
)

use("ninshou/kaiin", %i[invite prepared])
use("settei")

@doc """
settings: what the demo runs with when it is told nothing.

    settings[:auth][:mode] #=> "passkey"
"""
def settings()
  {
    door: {
      origin: "http://localhost:8490",
      listen: "127.0.0.1:8490",
      state_dir: "",
      from: "door@demo.example"
    },
    auth: {mode: "passkey", public: true, proxy_secret_file: ""}
  }
end

@doc """
screen: The demo's page.
"""
def screen(g)
  page(
    {
      title: "demo",
      lang: "en",
      body: [
        view(
          :main,
          {},
          [
            view(:h1, {}, ["demo"]),
            entrance(g),
            view(:h2, {}, ["You"]),
            devices_box(g)
          ]
        )
      ]
    }
  )
end

@doc """
given_by: The door with its settings, its limits and its letters.
"""
def given_by(set, tries, letters)
  d = set[:door]
  clock = () -> now_ms
  mailed = outbox(path_join(d[:state_dir], "outbox"), d[:from], "demo", clock)
  door = prepared(
    path_join(d[:state_dir], "door"),
    d[:origin],
    {title: "demo", policy: {backup: true}, tell: notices(mailed)}
  )
  given(
    door,
    clock,
    {
      mailed:,
      signup: true,
      tried: (k) -> allowed?(tries, k, now_ms),
      strike: (k) -> strike(tries, k, now_ms),
      may_post: (k) -> allowed?(letters, k, now_ms),
      posted: (k) -> strike(letters, k, now_ms)
    }
  )
end

@doc """
answered: The demo's answer to a request.
"""
def answered(set, tries, letters, req)
  g = given_by(set, tries, letters)
  site = router(
    append(
      routes(g),
      [
        route("GET", "/", (_r) -> screen(g)),
        route(
          "GET",
          "/app.js",
          fn(_r)
            response(
              200,
              "text/javascript; charset=utf-8",
              loader(%i[passkey devices])
            )
          end
        ),
        route("GET", "/me", (r) -> json(200, {name: r[:caller][:name]}))
      ]
    ),
    {shell: {script: "/app.js"}}
  )
  file = set[:auth][:proxy_secret_file]
  opts = {
    public: set[:auth][:public],
    open: (path) -> member?(path, %w[/ /app.js]),
    proxy_secret: if file != ""
      trim(read_file(file))
    end
  }
  served = serving(
    [authenticate(g, opts)],
    [tune(:authenticate, "default", {mode: set[:auth][:mode]})],
    silent,
    (r) -> dispatch(site, r)
  )
  handle = served[:handler]
  handle(req)
end

@doc """
main: Serves the demo, or prints an invitation.
"""
def main()
  set = settei::read("ninshou", settings)
  checked_mode(set[:auth][:mode], set[:auth][:public])
  if set[:door][:state_dir] == ""
    raise(:bad_settings, "door.state_dir is not set")
  end
  tries = kept(limiter(20, 60000))
  letters = kept(limiter(5, 3_600_000))
  if argv == ["invite"]
    g = given_by(set, tries, letters)
    write_stdout(unlines([link(g, invite(g[:door], {}, now_ms))]))
  else
    serve_supervised(
      set[:door][:listen],
      "/healthz",
      (req) -> answered(set, tries, letters, req),
      "ninshou-demo"
    )
  end
end
