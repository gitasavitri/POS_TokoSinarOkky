/// Modal (uang yang dikeluarkan untuk membeli barang): jumlah × HPP per satuan, dalam rupiah bulat.
int modalBaris({required int jumlah, required int hpp}) {
  if (jumlah < 0 || hpp < 0) throw ArgumentError('Jumlah dan HPP tidak boleh negatif');
  return jumlah * hpp;
}

/// Total modal satu nota barang masuk: jumlah semua baris (jumlah × HPP).
int totalModal(Iterable<({int jumlah, int hpp})> baris) =>
    baris.fold<int>(0, (s, b) => s + modalBaris(jumlah: b.jumlah, hpp: b.hpp));
