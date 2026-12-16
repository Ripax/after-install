#!/usr/bin/env bash
set -euo pipefail

script=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/bash/bin/tag
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT

git init --quiet --bare --initial-branch=main "$temp/remote.git"
git init --quiet --initial-branch=main "$temp/project"
git -C "$temp/project" config user.name 'Test User'
git -C "$temp/project" config user.email 'test@example.com'
printf 'v1.2.3\n------\n' > "$temp/project/RELEASE_NOTES.rst"
git -C "$temp/project" add RELEASE_NOTES.rst
git -C "$temp/project" commit --quiet -m 'Initial release'
git -C "$temp/project" remote add origin ../remote.git
git -C "$temp/project" push --quiet origin main
mkdir "$temp/project/nested"

cd "$temp/project/nested"
output=$(bash "$script" --dry-run 2>&1)
[[ $output == *'Detected project: project'* ]]
[[ $output == *'Using origin: ../remote.git'* ]]
[[ $output == *'Using version from release notes: v1.2.3'* ]]
[[ $output == *'Dry run completed successfully.'* ]]
[[ $output == *'Cleaned up temporary workspace.'* ]]
[[ -z $(git -C "$temp/remote.git" tag -l) ]]

output=$(bash "$script" --dry-run v1.2.3 2>&1)
[[ $output == *'Provided tag matches release notes: v1.2.3'* ]]
output=$(bash "$script" --dry-run "$temp/remote.git" v1.2.3 2>&1)
[[ $output == *'Dry run completed successfully.'* ]]
bash "$script" --help >/dev/null 2>&1

if bash "$script" --dry-run v1.2.3 v1.2.3 >/dev/null 2>&1; then
    printf 'Multiple versions were accepted\n' >&2
    exit 1
fi

cd "$temp/project"
output=$(env GIT_COMMITTER_NAME='Test User' GIT_COMMITTER_EMAIL='test@example.com' \
    bash "$script" 2>&1)
[[ $output == *"Successfully tagged and pushed 'v1.2.3'."* ]]
[[ $(git -C "$temp/remote.git" rev-parse 'refs/tags/v1.2.3^{}') == \
   $(git -C "$temp/remote.git" rev-parse refs/heads/main) ]]
[[ -z $(git tag -l v1.2.3) ]]

git -C "$temp/project" remote remove origin
if output=$(bash "$script" --dry-run 2>&1); then
    printf 'Missing origin was accepted\n' >&2
    exit 1
fi
[[ $output == *'No origin remote found'* ]]

cd "$temp"
if output=$(bash "$script" --dry-run 2>&1); then
    printf 'Missing repository was accepted\n' >&2
    exit 1
fi
[[ $output == *'Not inside a Git repository'* ]]
printf 'Tag script tests passed\n'