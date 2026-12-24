class DbRestorePatch < BasePatch
  class << self
    def always
      Cmd.ssh("sudo apt-get install -y awscli") unless Instance.installed?("aws")

      key = latest_backup_key
      path = File.join(Constants.remote_home_dir, key)

      aws_cmd("s3 cp #{Shellwords.escape("s3://#{Constants.backup_bucket}/#{key}")} #{Shellwords.escape(path)}")

      Instance.stop_service("job")
      Instance.stop_service("api")

      begin
        Cmd.ssh(restore_command(key, path))
        Cmd.ssh("sudo -u postgres psql -d #{Constants.db_name} -c \"REASSIGN OWNED BY #{Constants.deploy_user} TO #{Constants.app_user}\"")
        Instance.start_service(:postgresql)

        Cmd.ssh("rm -f #{Shellwords.escape(path)}")
      ensure
        Instance.start_service("job")
        Instance.start_service("api")
      end
    end

    private

    def restore_command(key, path)
      if key.end_with?(".dump")
        "pg_restore --clean --if-exists --no-owner --exit-on-error -d #{Shellwords.escape(Constants.db_name)} #{Shellwords.escape(path)}"
      else
        "psql -v ON_ERROR_STOP=1 #{Shellwords.escape(Constants.db_name)} < #{Shellwords.escape(path)}"
      end
    end

    def aws_cmd(cmd)
      Cmd.ssh(
        [
          "read -r AWS_ACCESS_KEY_ID; read -r AWS_SECRET_ACCESS_KEY;",
          "export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY;",
          "export AWS_REQUEST_CHECKSUM_CALCULATION=WHEN_REQUIRED;",
          "export AWS_RESPONSE_CHECKSUM_VALIDATION=WHEN_REQUIRED;",
          "aws --endpoint-url #{Constants.backup_endpoint}",
          cmd,
        ].join(" "),
        stdin: "#{Constants.backup_access_key_id}\n#{Constants.backup_secret_access_key}\n",
      )
    end

    def latest_backup_key
      key = backup_keys.last
      raise "No valid #{Constants.db_name} backup found in #{Constants.backup_bucket}" if key.blank?

      key
    end

    def backup_keys
      pattern = /\A#{Regexp.escape(Constants.db_name)}_(?:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_)?(\d+)\.(?:sql|dump)\z/
      result = aws_cmd("s3 ls #{Shellwords.escape("s3://#{Constants.backup_bucket}/")}")

      result
        .split("\n")
        .map(&:split)
        .map(&:last)
        .filter_map { |key| (match = pattern.match(key.to_s)) && [ match[1].to_i, key ] }
        .sort
        .map(&:last)
    end
  end
end

# module Patches
#   class DbRestore < Base
#     class << self
#       def needed?
#         return false unless backups_setup?
#         return false unless Instance.exists?

#         true
#       end

#       def apply
#         Instance.stop_service(:postgresql)
#         sleep(5)

#         install_aws_cli

#         key = backup_keys.last
#         path = "#{home}/#{key}"

#         remote_cmd("#{aws_cli_s3} cp s3://#{Secrets.all.dig(:backup_bucket, :bucket)}/#{key} #{path}")
#         remote_cmd("psql #{db_name} < #{path}")

#         sleep(5)
#         Instance.start_service(:postgresql)
#       ensure
#         remote_cmd("rm -f #{path}")
#       end
#     end
#   end
# end
