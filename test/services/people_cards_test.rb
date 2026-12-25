require "test_helper"

# People::Cards (PEOPLE.md, "From a person's contacts"): someone new, someone
# known, or a question, and never a handle taken from whoever has it.
class PeopleCardsTest < ActiveSupport::TestCase
  setup do
    Current.clearance = "personal"
    @by = People::Writer.new(principal: @principal, surface: "app:Test iPhone")
  end

  def import(*cards, realm: "personal")
    People::Cards.import({ "cards" => cards, "realm" => realm }, by: @by)["results"]
  end

  def card(name, *addresses, **rest)
    { "name" => name, "handles" => addresses.map { |a| { "address" => a } } }.merge(rest.stringify_keys)
  end

  def known(name, *handles, realm: "personal", **rest)
    People.create({ "display_name" => name, "handles" => handles, "realm" => realm }.merge(rest.stringify_keys), by: @by)
  end

  def addresses(person) = person.reload.handles.map(&:address).sort

  test "a new card makes a person, the sender's, and sending it again changes nothing" do
    eugene = { "name" => "Eugene Fox", "names" => [ "Geno" ], "key_dates" => [ { "kind" => "birthday", "date" => "--03-09" } ],
               "handles" => [ { "address" => "\u202A(555)\u00A0000\u20111111\u202C", "kind" => "phone", "label" => "mobile" },
                              { "address" => "Eugene@Example.com", "kind" => "email" } ] }
    assert_equal "created", import(eugene).sole["outcome"]
    person = Person.sole
    assert_equal [ "Eugene Fox", [ "Geno" ], "personal", @principal ], [ person.display_name, person.names, person.realm, person.principal ]
    assert_equal %w[+15550001111 eugene@example.com], addresses(person)
    assert_equal "mobile", person.handles.find_by(kind: "phone").label
    assert_equal "--03-09", person.key_dates.sole["date"]

    assert_equal "unchanged", import(eugene).sole["outcome"]
    assert_equal 1, Person.count
  end

  test "someone known by a handle and a name is filled in, keeping their realm and what was said of them" do
    eugene = known("Eugene", "+15550001111", realm: "household", "key_dates" => [ { "kind" => "birthday", "date" => "1984-03-09" } ])
    result = import(card("Eugene Fox", "5550001111", "eugene@example.com", key_dates: [ { "kind" => "birthday", "date" => "--01-01" } ])).sole
    assert_equal [ "updated", eugene.id ], [ result["outcome"], result.dig("person", "id") ]
    assert_equal [ "Eugene", [ "Eugene Fox" ], "household" ], eugene.reload.values_at(:display_name, :names, :realm)
    assert_equal "1984-03-09", eugene.key_dates.sole["date"]
    assert_equal %w[+15550001111 eugene@example.com], addresses(eugene)
    assert_equal "household", eugene.handles.find_by(kind: "email").realm
  end

  test "someone known only by their number takes the card's name" do
    person, = People.observe!("+15550001111", name: nil, realm: "personal", principal: @principal, by: @principal)
    assert_equal "updated", import(card("Eugene Fox", "5550001111")).sole["outcome"]
    assert_equal [ "Eugene Fox", [] ], person.reload.values_at(:display_name, :names)
  end

  test "a number under another name is a question, changing nothing until a person answers" do
    bob = known("Bob Fox", "+15550001111")
    tara = card("Tara Fox", "5550001111", "tara@example.com")
    result = import(tara).sole
    assert_equal [ "unsure", [ { "id" => bob.id, "display_name" => "Bob Fox", "handles" => [ "+15550001111" ] } ] ], result.values_at("outcome", "people")
    assert_equal [ 1, %w[+15550001111] ], [ Person.count, addresses(bob) ]

    result = import(tara.merge("person" => "new")).sole
    assert_equal [ "created", [ { "address" => "+15550001111", "reason" => "Bob Fox's" } ] ], result.values_at("outcome", "left_out")
    assert_equal %w[+15550001111], addresses(bob)
    assert_equal "unchanged", import(tara).sole["outcome"], "her own address settles it from then on"
  end

  test "told who it is, a card is theirs, and is known by its name after" do
    geno = known("Geno", "+15550001111")
    fox = card("Eugene Fox", "5550001111", "eugene@example.com")
    assert_equal "unsure", import(fox).sole["outcome"]
    assert_equal "updated", import(fox.merge("person" => geno.id)).sole["outcome"]
    assert_equal [ [ "Eugene Fox" ], 2 ], [ geno.reload.names, geno.handles.count ]
    assert_equal "unchanged", import(fox).sole["outcome"]
  end

  test "one card across two records of one name asks, and merges nothing" do
    known("Eugene Fox", "+15550001111")
    known("Eugene Fox", "eugene@example.com")
    result = import(card("Eugene Fox", "5550001111", "eugene@example.com")).sole
    assert_equal [ "unsure", 2 ], [ result["outcome"], result["people"].size ]
    assert_equal 2, Person.live.count
  end

  test "names agree when one is the other said shorter, but not across generations" do
    agree = ->(a, b) { People::Cards.agree?(People::Cards.words(a), People::Cards.words(b)) }
    assert agree.("José Díaz", "jose diaz")
    assert agree.("Eugene", "Eugene Fox")
    assert agree.("山田 太郎", "山田 太郎")
    refute agree.("山田", "佐藤")
    refute agree.("山田 Taro", "佐藤 Taro")
    refute agree.("Fox", "Eugene Fox")
    refute agree.("John Smith", "John Smith Jr.")
  end

  test "what hob cannot read is left out, a card with nothing left is refused, and the others go on" do
    ana = card("Ana", "ana@example.com", "555-1234")
    ana["handles"] << { "address" => "555-000-1111 x5", "kind" => "phone" }
    results = import(ana, card("Nobody", "555-1234"), card("", "b@example.com"),
                     card("Bo", "bo@example.com"))
    assert_equal %w[created refused refused created], results.pluck("outcome")
    assert_equal [ "no area code", "not a number hob can read" ], results.first["left_out"].pluck("reason")
  end

  test "a handle held out of sight refuses that card only, naming no one" do
    Current.set(clearance: "intimate") { clearance!("intimate"); known("Secret", "+15550001111", realm: "intimate") }
    clearance!("personal")
    refused, made = import(card("Eugene", "5550001111"), card("Ana", "ana@example.com"))
    assert_equal %w[refused created], [ refused["outcome"], made["outcome"] ]
    refute_match(/Secret/, refused.to_json)
  end

  test "a toll-free work line does not make someone a service; having nothing else does" do
    import(card("Ana", "+18005550100", "ana@example.com"), card("The Bank", "+18335550100"))
    assert_equal [ false, true ], Person.order(:display_name).pluck(:automated)
  end

  test "a batch too big, or a realm above the key, is refused whole" do
    assert_raises(People::Invalid) { import(*Array.new(101) { |i| card("P", "p#{i}@example.com") }) }
    assert_raises(People::Invalid) { import(card("Ana", "ana@example.com"), realm: "intimate") }
    assert_equal 0, Person.count
  end

  test "listing an address book does not ask about each person in it" do
    import(*Array.new(40) { |i| card("Person #{i}", "p#{i}@example.com") })
    queries = 0
    counter = ->(*) { queries += 1 }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { assert_equal 40, People.list["matched"] }
    assert_operator queries, :<, 20
  end
end
