package io.github.secureazure.catalog;

import java.util.List;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api")
class CatalogController {

    private static final List<Product> PRODUCTS = List.of(
            new Product(1, "Notebook"),
            new Product(2, "Desk Lamp"),
            new Product(3, "USB-C Cable"));

    private final String version;

    CatalogController(@Value("${app.version}") String version) {
        this.version = version;
    }

    @GetMapping("/products")
    List<Product> products() {
        return PRODUCTS;
    }

    @GetMapping("/products/{id}")
    ResponseEntity<Product> product(@PathVariable long id) {
        return ResponseEntity.of(PRODUCTS.stream().filter(product -> product.id() == id).findFirst());
    }

    @GetMapping("/version")
    Version version() {
        return new Version(version);
    }

    record Product(long id, String name) {}

    record Version(String version) {}
}
