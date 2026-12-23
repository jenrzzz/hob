class Current < ActiveSupport::CurrentAttributes
  attribute :principal, :api_key, :clearance, :surface
  # What a persona's beat may still say on IRC (PersonaLife::Visit::Allowance); nil is no limit.
  attribute :irc_lines
  # A line on IRC woke this beat (PersonaLife::Wake): what it says is not company (Irc::Company).
  attribute :woken
  # Console actions are held to what a look needs (Consoles::LOOKS): set in a persona's beat.
  # :closed when that beat may not open one at all (PersonaLife::Window#look).
  attribute :console_look
  # A person asked for dreams on this request (DreamDoor): X-Hob-Dreams: open.
  attribute :dreams_open
  # Images a persona's turn may hand to its agent's tools though they sit
  # above the agent's clearance: { digest => the conversation's realm },
  # only ones attached in that conversation (AgentTools, Shells.save_image).
  attribute :lent_images
end
