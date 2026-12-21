# Code TODOs (CODE_TODOS.md), every six hours from config/recurring.yml: the
# household's repos' TODO comments and TODO.md boxes, synced into one
# project. Quiet until HOB_CODE_TODOS_LIST and a GitHub token are set.
class CodeTodosSyncJob < ApplicationJob
  queue_as :default

  def perform
    return Rails.logger.info("code todos: HOB_CODE_TODOS_LIST or a GitHub token is not set; nothing synced") unless CodeTodos.configured?

    Clearance.with("intimate") do
      report = CodeTodos.sync!
      Rails.logger.info("code todos: #{report}")
      report
    end
  end
end
