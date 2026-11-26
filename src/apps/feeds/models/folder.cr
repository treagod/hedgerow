module Feeds
  # A user's folder: flat, one level, at most MAX_FOLDERS per user (ADR-0018, ADR-0027).
  class Folder < Marten::Model
    db_table :folders

    field :id, :big_int, primary_key: true, auto: true
    field :user, :many_to_one, to: Accounts::User, related: :folders, on_delete: :cascade
    field :name, :string, max_size: 100
    field :position, :int, default: 0
    field :collapsed, :bool, default: false # in the sidebar; remembered on the server (Phase 1.5)
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_unique_constraint :folders_user_name_uniq, field_names: [:user, :name]

    # The folder *name* of *user* and whether this call created it; nil when it is new and the user
    # has MAX_FOLDERS already (ADR-0027).
    def self.find_or_create(user : Accounts::User, name : String, now : Time = Time.utc) : {Folder?, Bool}
      if folder = user.folders.get(name: name)
        return {folder, false}
      end

      user_id = user.pk!.as(Int64)
      created = false
      Hedgerow::DB::Dialect.retry_busy do
        Folder.transaction do
          Queries.lock_user(user_id) # two creates at once cannot pass the limit
          count = Folder.filter(user_id: user_id).count
          Hedgerow::Checkpoint.reach(:folder_counted)
          created = count < MAX_FOLDERS && Queries.insert_folder(user_id, name, count.to_i, now)
        end
      end
      {Folder.get(user_id: user_id, name: name), created}
    end
  end
end
