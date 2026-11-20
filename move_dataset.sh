#!/bin/sh
#SBATCH --account=ACF-UTK0011
#SBATCH --partition=short
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=48
#SBATCH --time=03:00:00
#SBATCH --output=/dev/null
#SBATCH --error=/dev/null

set -x

if test $# -ne 3
then
  echo \
    usage: \
    sbatch move_dataset.sh \
    dataset_dir \
    destination_dir \
    threads 1>&2
  exit 1
fi

if ! test -d "$1"
then
  echo error: bad dataset directory 1>&2
  exit 2
fi

dir="$1"

if ! test -d "$2"
then
  echo error: bad destination directory 1>&2
  exit 2
fi

dest="$2"

if test "$3" -lt 1
then
  echo error: bad number of threads 1>&2
  exit 3
fi

threads="$3"

name=`echo "$dir" | sed 's/.*\///'`

mkdir \
  "$dest"/"$name" \
  "$dest"/"$name"/event \
  "$dest"/"$name"/event/images \
  "$dest"/"$name"/event/images/train \
  "$dest"/"$name"/event/images/test \
  "$dest"/"$name"/event/labels \
  "$dest"/"$name"/event/labels/train \
  "$dest"/"$name"/event/labels/test

cd "$dir"/event

np=0

for i in images labels
do
  cd $i
  for j in train test
  do
    cd $j
    for k in ? ?? ???
    do
      ( cp -r $k "$dest"/"$name"/event/$i/$j ) &
      np=$((np+1))
      if test $np -eq "$threads"
      then
        wait
        np=0
      fi
    done
    cd ..
  done
  cd ..
done

wait

set +x
