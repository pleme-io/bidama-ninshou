@moduledoc """
shiyou (仕様): what ninshou keeps and what it owes. This is the one place to change first; `spec/check.b` holds it against the code.

    size(promises) #=> 32
"""

use("retsu", [:size])

@doc """
promises: What ninshou keeps. Each `name` is the name of a test, and `says` is the promise in plain words.

    promises[0][:name] #=> "a person signs up by a mailed link, signs in, and signs out"
"""
def promises()
  [
    {
      name: "a person signs up by a mailed link, signs in, and signs out",
      says: "signing up needs a mail address and a passkey, and never a password"
    },
    {
      name: "nobody without a passkey is told anything, in the same words",
      says: "every refusal to a stranger is the same answer"
    },
    {
      name: "a letter is promised in the same words to everyone, and sent to few",
      says: "asking for a letter never tells who is a member, and floods nobody"
    },
    {
      name: "mail brings a person back only where it was told it may, and the old devices are out",
      says: "mail opens a door only where the service said so"
    },
    {
      name: "a device is added and removed after a fresh proof, and its keeper is told what is left",
      says: "what is risky asks the passkey again, and the page can tell the passkey's keeper what is left"
    },
    {
      name: "a backup code leads to a new passkey",
      says: "a lost device is a backup code away, where the service allows it"
    },
    {
      name: "too many wrong tries hold back strangers, and never a device that joined",
      says: "a stranger who guesses cannot keep a person out"
    },
    {
      name: "a login in front is believed only with its secret, and off is never public",
      says: "a service open to anyone always asks who is there"
    },
    {
      name: "a setting written wrong leaves the door closed",
      says: "a mistake in the settings never lets anyone in"
    },
    {
      name: "a chart offers every way the door knows, and none that leaves a public service open",
      says: "a Helm chart carries the door as one flag, and refuses to install a public service with nobody at the door"
    },
    {
      name: "a letter goes in the outbox for what a person is told, and nothing for a sign-in",
      says: "a person is written when their devices change"
    },
    {
      name: "a screen offers only the ways the door has",
      says: "a screen never shows a way in the door refuses"
    },
    {
      name: "a person joins with an invite, once and in time, and enters with the passkey alone",
      says: "an invite works once and soon ends, and no file holds one, nor a session"
    },
    {
      name: "an answer opens the door once, so one that was overheard opens nothing",
      says: "an answer seen on the way cannot be used again"
    },
    {
      name: "of two at the same moment, one is first",
      says: "what may happen once happens once, whoever asks together"
    },
    {
      name: "a session ends, rests only so long, and is over with its key",
      says: "a session ends by itself, and with the passkey that opened it"
    },
    {
      name: "what is risky asks for a proof made just now",
      says: "an open page left alone cannot change who may come in"
    },
    {
      name: "a removed device is out at once, and the last one stays",
      says: "a removed device is out at once, and nobody locks themselves out"
    },
    {
      name: "a person has only so many devices",
      says: "a stolen session cannot fill the roster"
    },
    {
      name: "a backup code brings a person back once, and the lost devices are out",
      says: "a backup code works once and replaces what was lost"
    },
    {
      name: "backup codes open nothing unless the door was told they may",
      says: "backup codes are off until a service turns them on"
    },
    {
      name: "each thing that happens is told, with whom to write to",
      says: "a service can write to the person each time"
    },
    {
      name: "a file that cannot be read is never taken for a key that is gone",
      says: "a fault never tells a passkey's keeper to drop a good key"
    },
    {
      name: "a code says whether a name is still to be given, and mail finds its person",
      says: "nobody is asked for a name the door already has"
    },
    {
      name: "everyone can be forgotten, and the seal is made once",
      says: "a service can start again from nobody"
    },
    {
      name: "an enrolment gives the key the device made, and who keeps it",
      says: "the key is read from the device's own bytes, and its keeper is named"
    },
    {
      name: "a sign-in is good for the key that signed it, and only at this page, in time and with its holder checked",
      says: "a sign-in at a look-alike page opens nothing"
    },
    {
      name: "a key whose counter goes back was copied, and one that never counts is not",
      says: "a copied key is refused"
    },
    {
      name: "an enrolment names one key of the right kind, the same one the browser names",
      says: "only the kind of key this can check is taken"
    },
    {
      name: "a browser is asked for a passkey it can find again, checked, and not one the person has",
      says: "a device always checks who holds it, and never makes a second key for one person"
    },
    {
      name: "every loop is walked in a real browser",
      says: "signing up by mail, signing in and out, a second device and removing one are tried in real browsers with every change"
    },
    {
      name: "a lost device is replaced by a backup code in a real browser, and a copied one is refused",
      says: "getting back in, a copied passkey and a flood of guesses are tried in real browsers with every change"
    }
  ]
end

@doc """
owed: What ninshou wants and has not built, in building order: a `name` for the test that will hold it, what it `says`, and the names it comes `after`.

    size(owed) #=> 0
"""
def owed()
  []
end
