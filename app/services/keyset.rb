# A page of rows, newest first, with a cursor made of the last row's
# (created_at, id), so a page never repeats or skips one however many arrive
# meanwhile. A cursor that does not parse reads from the start.
#
#   rows, following = Keyset.page(scope, before: params[:before], limit: 50)
module Keyset
  module_function

  def page(scope, before:, limit:)
    table = scope.klass.table_name
    at, id = parse(before)
    scope = scope.where("(#{table}.created_at, #{table}.id) < (?, ?)", at, scope.klass.type_for_attribute("id").cast(id)) if at
    rows = scope.reorder(created_at: :desc, id: :desc).limit(limit + 1).to_a
    last = rows[limit - 1] if rows.size > limit
    [ rows.first(limit), last && "#{last.created_at.utc.iso8601(6)}~#{last.id}" ]
  end

  def parse(cursor)
    time, id = cursor.to_s.split("~", 2)
    return nil if time.blank? || id.blank?

    [ Time.iso8601(time), id ]
  rescue ArgumentError
    nil
  end
end
