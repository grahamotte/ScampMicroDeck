export const repoUrl = (githubRepo?: string | null) => {
  const name = githubRepo?.match(/^(?:git@github\.com:|https:\/\/github\.com\/)([\w.-]+\/[\w.-]+?)(?:\.git)?$/)?.[1];
  return name ? `https://github.com/${name}` : undefined;
};
