class Slip
  # The slips a person wrote for a persona and kept to give again
  # (MEMORY.md, "A slip"): each a name and everything a slip is given with.
  # Kept on the persona beside the slip itself (`personas.slip.shelf`), so
  # every door that can give one reads the same shelf, and she can read it
  # from none of them.
  #
  # A recipe is not a slip: nothing is in force until it is given
  # (`Slip.give!` with its fields), and it is checked against her sheet
  # again then, since an entry it rewrites may be gone by that time.
  module Shelf
    # How many a persona's shelf holds.
    SIZE = 40
    NAME_LIMIT = 60

    module_function

    # -> the recipes this reader may see, by name: one written for a higher
    # realm is not shown below it.
    def of(persona)
      Array(persona&.slip.to_h["shelf"])
        .select { |recipe| Realm.rank_of(recipe["realm"]) <= Realm.rank_of(Clearance.current) }
        .sort_by { |recipe| recipe["name"].downcase }
    end

    # -> the recipe of that name, or nil. A name is matched without its case.
    def find(persona, name)
      wanted = key(name)
      of(persona).find { |recipe| key(recipe["name"]) == wanted }
    end

    # Writes one down, over any of the same name. -> the recipe.
    def keep!(persona, by:, name:, level:, ops:, minutes: nil, realm: nil, flicker: true, voice: nil, now: Time.current)
      raise Gateway::Invalid, "a slip is a person's to write" unless by&.trusted?

      name = name.to_s.squish
      raise Gateway::Invalid, "name is 1 to #{NAME_LIMIT} characters" if name.empty? || name.length > NAME_LIMIT
      raise Gateway::Invalid, "name has no slash in it" if name.include?("/")

      recipe = Slip.checked(persona, level: level, minutes: minutes, realm: realm, ops: ops, voice: voice)
                   .merge("name" => name, "flicker" => flicker != false, "saved_at" => now.utc.iso8601)
      others = all(persona).reject { |kept| key(kept["name"]) == key(name) }
      raise Gateway::Invalid, "the shelf holds #{SIZE}: forget one first" if others.size >= SIZE

      write!(persona, others + [ recipe ])
      recipe
    end

    # -> the recipe that was forgotten, or nil.
    def drop!(persona, name)
      recipe = find(persona, name) or return nil
      write!(persona, all(persona).reject { |kept| key(kept["name"]) == key(recipe["name"]) })
      recipe
    end

    def all(persona)
      Array(persona.slip.to_h["shelf"])
    end

    def write!(persona, recipes)
      persona.update_columns(slip: persona.slip.to_h.merge("shelf" => recipes))
    end

    def key(name)
      name.to_s.squish.downcase
    end
  end
end
